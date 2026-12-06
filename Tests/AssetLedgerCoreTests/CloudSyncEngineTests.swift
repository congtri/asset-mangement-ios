import Testing
@testable import AssetLedgerCore

private actor FakeSyncTransport: SyncTransport {
    var account: SyncAccountState = .available
    var remote: SyncRemoteEnvelope?
    var uploads: [SyncDocument] = []
    var uploadAttempts = 0
    var fetchCount = 0
    var fetchError: SyncTransportError?
    var conflictOnce = false
    var conflictReplacement: SyncDocument?

    func setRemote(_ envelope: SyncRemoteEnvelope?) { remote = envelope }
    func setFetchError(_ error: SyncTransportError?) { fetchError = error }
    func setConflictOnce(replacement: SyncDocument?) {
        conflictOnce = true
        conflictReplacement = replacement
    }
    func setAccount(_ state: SyncAccountState) { account = state }

    func accountStatus() async throws -> SyncAccountState { account }

    func fetch(knownRevision: String?) async throws -> SyncRemoteEnvelope? {
        fetchCount += 1
        if let fetchError {
            self.fetchError = nil
            throw fetchError
        }
        guard let remote else { return nil }
        if let knownRevision, knownRevision == remote.revision {
            return SyncRemoteEnvelope(
                revision: remote.revision,
                changeTag: remote.changeTag,
                modifiedAt: remote.modifiedAt,
                deviceId: remote.deviceId,
                document: nil
            )
        }
        return remote
    }

    func upload(_ document: SyncDocument, expectedChangeTag: String?) async throws -> SyncRemoteEnvelope {
        uploadAttempts += 1
        if conflictOnce {
            conflictOnce = false
            if let conflictReplacement {
                remote = SyncRemoteEnvelope(
                    revision: conflictReplacement.revision,
                    changeTag: "replacement-tag",
                    modifiedAt: conflictReplacement.modifiedAt,
                    deviceId: conflictReplacement.deviceId,
                    document: conflictReplacement
                )
            }
            throw SyncTransportError.conflict
        }
        uploads.append(document)
        let envelope = SyncRemoteEnvelope(
            revision: document.revision,
            changeTag: "tag-\(uploads.count)",
            modifiedAt: document.modifiedAt,
            deviceId: document.deviceId,
            document: document
        )
        remote = envelope
        return envelope
    }
}

@Suite("Cloud sync engine")
struct CloudSyncEngineTests {
    private func asset(_ id: String, value: Int, updatedAt: String) -> Asset {
        Asset(id: id, name: id, group: .cash, value: value, updatedAt: updatedAt)
    }

    private func document(
        revision: String,
        deviceId: String = "device-b",
        assets: [Asset],
        modified: [String: String]
    ) -> SyncDocument {
        SyncDocument(
            revision: revision,
            modifiedAt: "2026-01-03T00:00:00.000Z",
            deviceId: deviceId,
            assets: assets,
            entityModifiedAt: modified
        )
    }

    private func remote(
        _ document: SyncDocument,
        changeTag: String = "server-tag"
    ) -> SyncRemoteEnvelope {
        SyncRemoteEnvelope(
            revision: document.revision,
            changeTag: changeTag,
            modifiedAt: document.modifiedAt,
            deviceId: document.deviceId,
            document: document
        )
    }

    @Test func firstSyncUploadsWhenCloudIsEmpty() async throws {
        let transport = FakeSyncTransport()
        let engine = SyncEngine(transport: transport)
        let ledger = LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        let state = SyncTracker.makeState(data: ledger, deviceId: "device-a")

        let outcome = try await engine.synchronize(ledger: ledger, state: state)

        let uploads = await transport.uploads
        #expect(outcome.uploaded)
        #expect(!outcome.downloaded)
        #expect(uploads.count == 1)
        #expect(uploads.first?.assets.first?.value == 100)
        #expect(outcome.state.lastServerRevision == uploads.first?.revision)
        #expect(!outcome.state.localDirty)
    }

    @Test func unchangedRevisionDoesNothing() async throws {
        let transport = FakeSyncTransport()
        let engine = SyncEngine(transport: transport)
        let ledger = LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        var state = SyncTracker.makeState(data: ledger, deviceId: "device-a")
        state.localDirty = false
        state.lastServerRevision = "r1"
        await transport.setRemote(
            SyncRemoteEnvelope(
                revision: "r1",
                changeTag: "tag1",
                modifiedAt: "2026-01-01T00:00:00.000Z",
                deviceId: "device-b",
                document: nil
            )
        )

        let outcome = try await engine.synchronize(ledger: ledger, state: state)

        let uploads = await transport.uploads
        #expect(!outcome.uploaded)
        #expect(!outcome.downloaded)
        #expect(uploads.isEmpty)
        #expect(outcome.state.lastServerRevision == "r1")
    }

    @Test func remoteNewerDataIsAppliedWithoutUpload() async throws {
        let transport = FakeSyncTransport()
        let engine = SyncEngine(transport: transport)
        let ledger = LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        var state = SyncTracker.makeState(data: ledger, deviceId: "device-a")
        state.localDirty = false
        state.lastServerRevision = "r0"
        state.entityModifiedAt["asset:a1"] = "2026-01-01T00:00:00.000Z"

        let newer = document(
            revision: "r1",
            assets: [asset("a1", value: 200, updatedAt: "t2")],
            modified: ["asset:a1": "2026-01-02T00:00:00.000Z"]
        )
        await transport.setRemote(remote(newer, changeTag: "tag1"))

        let outcome = try await engine.synchronize(ledger: ledger, state: state)

        #expect(outcome.ledger.assets.first?.value == 200)
        #expect(outcome.downloaded)
        #expect(!outcome.uploaded)
        #expect(await transport.uploads.isEmpty)
        #expect(outcome.state.lastServerRevision == "r1")
    }

    @Test func localNewerDataIsUploaded() async throws {
        let transport = FakeSyncTransport()
        let engine = SyncEngine(transport: transport)
        let ledger = LedgerData(assets: [asset("a1", value: 300, updatedAt: "t3")])
        var state = SyncTracker.makeState(data: ledger, deviceId: "device-a")
        state.localDirty = true
        state.entityModifiedAt["asset:a1"] = "2026-01-03T00:00:00.000Z"

        let older = document(
            revision: "r0",
            assets: [asset("a1", value: 100, updatedAt: "t1")],
            modified: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )
        await transport.setRemote(remote(older, changeTag: "tag0"))

        let outcome = try await engine.synchronize(ledger: ledger, state: state)

        let uploads = await transport.uploads
        #expect(outcome.uploaded)
        #expect(uploads.count == 1)
        #expect(uploads.first?.assets.first?.value == 300)
        #expect(!outcome.state.localDirty)
    }

    @Test func conflictRefetchesMergesAndRetries() async throws {
        let transport = FakeSyncTransport()
        let engine = SyncEngine(transport: transport)
        let ledger = LedgerData(assets: [asset("a1", value: 300, updatedAt: "t3")])
        var state = SyncTracker.makeState(data: ledger, deviceId: "device-a")
        state.localDirty = true
        state.entityModifiedAt["asset:a1"] = "2026-01-03T00:00:00.000Z"

        let older = document(
            revision: "r0",
            assets: [asset("a1", value: 100, updatedAt: "t1")],
            modified: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )
        await transport.setRemote(remote(older, changeTag: "tag0"))

        let replacement = document(
            revision: "r1",
            assets: [
                asset("a1", value: 100, updatedAt: "t1"),
                asset("b1", value: 400, updatedAt: "t2"),
            ],
            modified: [
                "asset:a1": "2026-01-01T00:00:00.000Z",
                "asset:b1": "2026-01-02T00:00:00.000Z",
            ]
        )
        await transport.setConflictOnce(replacement: replacement)

        let outcome = try await engine.synchronize(ledger: ledger, state: state)

        let uploads = await transport.uploads
        let attempts = await transport.uploadAttempts
        #expect(uploads.count == 1)
        #expect(attempts == 2)
        #expect(outcome.uploaded)
        #expect(outcome.ledger.assets.count == 2)
        #expect(outcome.ledger.assets.first { $0.id == "a1" }?.value == 300)
        #expect(outcome.ledger.assets.first { $0.id == "b1" }?.value == 400)
    }

    @Test func networkFailureIsPropagated() async throws {
        let transport = FakeSyncTransport()
        let engine = SyncEngine(transport: transport)
        let ledger = LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        let state = SyncTracker.makeState(data: ledger, deviceId: "device-a")
        await transport.setFetchError(.network)

        do {
            _ = try await engine.synchronize(ledger: ledger, state: state)
            Issue.record("Expected a network error")
        } catch let error as SyncTransportError {
            #expect(error == .network)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func accountStatesMapToBlockingStatuses() {
        #expect(SyncAccountGate.blockingStatus(for: .available) == nil)
        #expect(SyncAccountGate.blockingStatus(for: .noAccount) == .signedOut)
        #expect(SyncAccountGate.blockingStatus(for: .restricted) == .unavailable)
        #expect(SyncAccountGate.blockingStatus(for: .unavailable) == .unavailable)
    }
}
