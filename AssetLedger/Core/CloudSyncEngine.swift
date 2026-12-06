import Foundation

/// Pure synchronization pipeline: fetch, merge, apply, upload. It has no
/// CloudKit or UI dependency, so it can be tested with an in-memory transport.
actor SyncEngine {
    private let transport: any SyncTransport

    init(transport: any SyncTransport) {
        self.transport = transport
    }

    func synchronize(ledger: LedgerData, state: SyncTrackerState) async throws -> SyncOutcome {
        var working = state
        let startedAt = SyncClock.now()

        let knownRevision = working.localDirty ? nil : working.lastServerRevision
        let remote = try await transport.fetch(knownRevision: knownRevision)

        // Server revision is unchanged and there are no local edits.
        if let remote, remote.document == nil {
            working.lastSyncAt = startedAt
            working.localDirty = false
            return SyncOutcome(ledger: ledger, state: working, downloaded: false, uploaded: false)
        }

        let localDocument = SyncDocument(
            ledger: ledger,
            state: working,
            revision: SyncClock.revision(deviceId: working.deviceId),
            modifiedAt: startedAt
        )

        guard let remote else {
            let saved = try await transport.upload(localDocument, expectedChangeTag: nil)
            working.lastServerRevision = saved.revision
            working.lastSyncAt = startedAt
            working.localDirty = false
            return SyncOutcome(ledger: ledger, state: working, downloaded: false, uploaded: true)
        }

        guard let remoteDocument = remote.document else {
            throw SyncTransportError.invalidData
        }

        var merged = SyncMerge.merge(local: localDocument, remote: remoteDocument)
        var mergedLedger = merged.applying(to: ledger)
        var remoteEnvelope = remote

        if merged.sameContent(as: remoteDocument) {
            working.lastServerRevision = remote.revision
            working.lastSyncAt = startedAt
            working.localDirty = false
            working.entityModifiedAt = merged.entityModifiedAt
            working.tombstones = merged.tombstones
            return SyncOutcome(
                ledger: mergedLedger,
                state: working,
                downloaded: mergedLedger != ledger,
                uploaded: false
            )
        }

        // Upload the merged document, re-fetching and re-merging if another
        // device wins the record between fetch and save.
        for attempt in 1...3 {
            let revision = SyncClock.revision(deviceId: working.deviceId)
            merged.revision = revision
            merged.modifiedAt = SyncClock.now()
            merged.deviceId = working.deviceId

            do {
                let saved = try await transport.upload(merged, expectedChangeTag: remoteEnvelope.changeTag)
                working.lastServerRevision = saved.revision.isEmpty ? revision : saved.revision
                working.lastSyncAt = SyncClock.now()
                working.localDirty = false
                working.entityModifiedAt = merged.entityModifiedAt
                working.tombstones = merged.tombstones
                return SyncOutcome(
                    ledger: mergedLedger,
                    state: working,
                    downloaded: mergedLedger != ledger,
                    uploaded: true
                )
            } catch SyncTransportError.conflict {
                guard attempt < 3 else { throw SyncTransportError.retryExceeded }
                guard let fresh = try await transport.fetch(knownRevision: nil),
                      let freshDocument = fresh.document else {
                    throw SyncTransportError.invalidData
                }
                remoteEnvelope = fresh
                merged = SyncMerge.merge(local: merged, remote: freshDocument)
                mergedLedger = merged.applying(to: ledger)
            }
        }

        throw SyncTransportError.retryExceeded
    }
}
