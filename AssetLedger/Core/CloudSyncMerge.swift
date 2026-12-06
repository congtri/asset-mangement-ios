import Foundation

enum SyncMerge {
    /// Deterministic merge:
    /// 1. The newest `entityModifiedAt` wins.
    /// 2. An explicit deletion wins a tie at the same timestamp.
    /// 3. Two present versions at the same timestamp are ordered by their
    ///    canonical JSON encoding, so every device reaches the same result.
    /// Snapshots are additionally deduplicated by period because the app
    /// assumes one snapshot per period.
    static func merge(local: SyncDocument, remote: SyncDocument) -> SyncDocument {
        let assets = mergeKind(
            kind: .asset,
            localValues: local.assets,
            remoteValues: remote.assets,
            id: \.id,
            fallbackTime: { $0.updatedAt.isEmpty ? $0.createdAt : $0.updatedAt },
            localModified: local.entityModifiedAt,
            remoteModified: remote.entityModifiedAt,
            localTombstones: local.tombstones,
            remoteTombstones: remote.tombstones
        )
        let liabilities = mergeKind(
            kind: .liability,
            localValues: local.liabilities,
            remoteValues: remote.liabilities,
            id: \.id,
            fallbackTime: { $0.updatedAt.isEmpty ? $0.createdAt : $0.updatedAt },
            localModified: local.entityModifiedAt,
            remoteModified: remote.entityModifiedAt,
            localTombstones: local.tombstones,
            remoteTombstones: remote.tombstones
        )
        let activities = mergeKind(
            kind: .activity,
            localValues: local.activities,
            remoteValues: remote.activities,
            id: \.id,
            fallbackTime: \.createdAt,
            localModified: local.entityModifiedAt,
            remoteModified: remote.entityModifiedAt,
            localTombstones: local.tombstones,
            remoteTombstones: remote.tombstones
        )
        let snapshots = mergeKind(
            kind: .snapshot,
            localValues: local.snapshots,
            remoteValues: remote.snapshots,
            id: \.id,
            fallbackTime: \.createdAt,
            localModified: local.entityModifiedAt,
            remoteModified: remote.entityModifiedAt,
            localTombstones: local.tombstones,
            remoteTombstones: remote.tombstones
        )
        let tradeFills = mergeKind(
            kind: .tradeFill,
            localValues: local.tradeFills,
            remoteValues: remote.tradeFills,
            id: \.id,
            fallbackTime: \.createdAt,
            localModified: local.entityModifiedAt,
            remoteModified: remote.entityModifiedAt,
            localTombstones: local.tombstones,
            remoteTombstones: remote.tombstones
        )

        var merged = local
        merged.format = SyncDocument.currentFormat
        merged.version = SyncDocument.currentVersion
        merged.deviceId = local.deviceId
        merged.assets = assets.values.sorted { $0.id < $1.id }
        merged.liabilities = liabilities.values.sorted { $0.id < $1.id }
        merged.activities = activities.values.sorted { $0.id < $1.id }
        merged.snapshots = snapshots.values.sorted { $0.id < $1.id }
        merged.tradeFills = tradeFills.values.sorted { $0.id < $1.id }
        merged.entityModifiedAt = assets.modified
            .merging(liabilities.modified, uniquingKeysWith: max)
            .merging(activities.modified, uniquingKeysWith: max)
            .merging(snapshots.modified, uniquingKeysWith: max)
            .merging(tradeFills.modified, uniquingKeysWith: max)
        merged.tombstones = assets.tombstones
            .merging(liabilities.tombstones, uniquingKeysWith: max)
            .merging(activities.tombstones, uniquingKeysWith: max)
            .merging(snapshots.tombstones, uniquingKeysWith: max)
            .merging(tradeFills.tombstones, uniquingKeysWith: max)

        let deduped = dedupeSnapshots(merged.snapshots, modifiedAt: merged.entityModifiedAt)
        merged.snapshots = deduped.values
        for id in deduped.removedIDs {
            merged.entityModifiedAt.removeValue(forKey: SyncKey.make(.snapshot, id))
        }
        return merged
    }

    // MARK: - Generic entity merge

    private struct MergeResult<T> {
        var values: [T]
        var modified: [String: String]
        var tombstones: [String: String]
    }

    private struct Candidate<T> {
        var time: String
        var value: T?
        var tieKey: String
    }

    private static func mergeKind<T: Encodable>(
        kind: SyncEntityKind,
        localValues: [T],
        remoteValues: [T],
        id: (T) -> String,
        fallbackTime: (T) -> String,
        localModified: [String: String],
        remoteModified: [String: String],
        localTombstones: [String: String],
        remoteTombstones: [String: String]
    ) -> MergeResult<T> {
        let localMap = indexed(localValues, id: id)
        let remoteMap = indexed(remoteValues, id: id)

        let localTombIDs = Set(localTombstones.keys.compactMap { key -> String? in
            guard SyncKey.hasKind(key, kind) else { return nil }
            return String(key.dropFirst(kind.rawValue.count + 1))
        })
        let remoteTombIDs = Set(remoteTombstones.keys.compactMap { key -> String? in
            guard SyncKey.hasKind(key, kind) else { return nil }
            return String(key.dropFirst(kind.rawValue.count + 1))
        })

        let ids = Set(localMap.keys)
            .union(remoteMap.keys)
            .union(localTombIDs)
            .union(remoteTombIDs)

        var values: [T] = []
        var modified: [String: String] = [:]
        var tombstones: [String: String] = [:]

        for itemID in ids {
            let key = SyncKey.make(kind, itemID)
            var candidates: [Candidate<T>] = []

            if let value = localMap[itemID] {
                let time = localModified[key] ?? fallbackTime(value)
                candidates.append(Candidate(time: time, value: value, tieKey: encoded(value)))
            }
            if let value = remoteMap[itemID] {
                let time = remoteModified[key] ?? fallbackTime(value)
                candidates.append(Candidate(time: time, value: value, tieKey: encoded(value)))
            }
            if let time = localTombstones[key] {
                candidates.append(Candidate(time: time, value: nil, tieKey: ""))
            }
            if let time = remoteTombstones[key] {
                candidates.append(Candidate(time: time, value: nil, tieKey: ""))
            }

            guard var winner = candidates.first else { continue }
            for candidate in candidates.dropFirst() where isNewer(candidate, than: winner) {
                winner = candidate
            }

            if let value = winner.value {
                values.append(value)
                modified[key] = winner.time
            } else {
                tombstones[key] = winner.time
            }
        }

        return MergeResult(values: values, modified: modified, tombstones: tombstones)
    }

    private static func isNewer<T>(_ candidate: Candidate<T>, than current: Candidate<T>) -> Bool {
        let comparison = SyncClock.compare(candidate.time, current.time)
        if comparison != 0 { return comparison > 0 }
        switch (candidate.value, current.value) {
        case (nil, nil):
            return false
        case (nil, _):
            return true // deletion wins a timestamp tie
        case (_, nil):
            return false
        case (.some, .some):
            return candidate.tieKey > current.tieKey
        }
    }

    private static func encoded<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func indexed<T>(_ values: [T], id: (T) -> String) -> [String: T] {
        var result: [String: T] = [:]
        for value in values {
            result[id(value)] = value
        }
        return result
    }

    // MARK: - Snapshot period deduplication

    private static func dedupeSnapshots(
        _ snapshots: [Snapshot],
        modifiedAt: [String: String]
    ) -> (values: [Snapshot], removedIDs: Set<String>) {
        var byPeriod: [String: Snapshot] = [:]
        for snapshot in snapshots {
            guard let existing = byPeriod[snapshot.period] else {
                byPeriod[snapshot.period] = snapshot
                continue
            }
            let existingTime = modifiedAt[SyncKey.make(.snapshot, existing.id)] ?? existing.createdAt
            let candidateTime = modifiedAt[SyncKey.make(.snapshot, snapshot.id)] ?? snapshot.createdAt
            let comparison = SyncClock.compare(candidateTime, existingTime)
            if comparison > 0
                || (comparison == 0 && snapshot.id > existing.id) {
                byPeriod[snapshot.period] = snapshot
            }
        }
        let kept = Set(byPeriod.values.map(\.id))
        let removed = Set(snapshots.map(\.id)).subtracting(kept)
        return (byPeriod.values.sorted { $0.id < $1.id }, removed)
    }
}

// MARK: - Local change tracker

enum SyncTracker {
    static func makeState(
        data: LedgerData,
        deviceId: String = UUID().uuidString.lowercased()
    ) -> SyncTrackerState {
        SyncTrackerState(
            deviceId: deviceId,
            entityModifiedAt: seedTimestamps(from: data),
            tombstones: [:],
            lastServerRevision: nil,
            lastSyncAt: nil,
            localDirty: true
        )
    }

    @discardableResult
    static func observe(
        previous: LedgerData,
        current: LedgerData,
        state: inout SyncTrackerState,
        at now: String
    ) -> Bool {
        var changed = false
        changed = changes(
            kind: .asset,
            previous: previous.assets,
            current: current.assets,
            id: \.id,
            state: &state,
            now: now
        ) || changed
        changed = changes(
            kind: .liability,
            previous: previous.liabilities,
            current: current.liabilities,
            id: \.id,
            state: &state,
            now: now
        ) || changed
        changed = changes(
            kind: .activity,
            previous: previous.activities,
            current: current.activities,
            id: \.id,
            state: &state,
            now: now
        ) || changed
        changed = changes(
            kind: .snapshot,
            previous: previous.snapshots,
            current: current.snapshots,
            id: \.id,
            state: &state,
            now: now
        ) || changed
        changed = changes(
            kind: .tradeFill,
            previous: previous.tradeFills,
            current: current.tradeFills,
            id: \.id,
            state: &state,
            now: now
        ) || changed

        if changed {
            state.localDirty = true
        }
        return changed
    }

    /// A backup restore replaces the local document. It must not generate
    /// tombstones for records that happen to be missing from the backup,
    /// otherwise restoring an old file could delete newer iCloud data. The
    /// tracker restarts from the restored entities and lets timestamps decide.
    static func resetAfterRestore(_ data: LedgerData, state: inout SyncTrackerState) {
        state.entityModifiedAt = seedTimestamps(from: data)
        state.tombstones = [:]
        state.localDirty = true
    }

    /// Erase-all is an explicit user action: tombstone every known record so
    /// the deletion propagates to other devices.
    static func resetAfterEraseAll(
        previous: LedgerData,
        state: inout SyncTrackerState,
        at now: String
    ) {
        let keys = seedTimestamps(from: previous).keys
        for key in keys {
            state.entityModifiedAt.removeValue(forKey: key)
            state.tombstones[key] = now
        }
        state.localDirty = true
    }

    static func seedTimestamps(from data: LedgerData) -> [String: String] {
        var map: [String: String] = [:]
        for asset in data.assets {
            let time = asset.updatedAt.isEmpty ? asset.createdAt : asset.updatedAt
            map[SyncKey.make(.asset, asset.id)] = time
        }
        for liability in data.liabilities {
            let time = liability.updatedAt.isEmpty ? liability.createdAt : liability.updatedAt
            map[SyncKey.make(.liability, liability.id)] = time
        }
        for activity in data.activities {
            map[SyncKey.make(.activity, activity.id)] = activity.createdAt
        }
        for snapshot in data.snapshots {
            map[SyncKey.make(.snapshot, snapshot.id)] = snapshot.createdAt
        }
        for fill in data.tradeFills {
            map[SyncKey.make(.tradeFill, fill.id)] = fill.createdAt
        }
        return map
    }

    // MARK: - Diff

    private static func changes<T: Equatable>(
        kind: SyncEntityKind,
        previous: [T],
        current: [T],
        id: (T) -> String,
        state: inout SyncTrackerState,
        now: String
    ) -> Bool {
        var old: [String: T] = [:]
        for value in previous { old[id(value)] = value }
        var new: [String: T] = [:]
        for value in current { new[id(value)] = value }
        var changed = false

        for (itemID, value) in new {
            let key = SyncKey.make(kind, itemID)
            if let previousValue = old[itemID] {
                guard previousValue != value else { continue }
            }
            state.entityModifiedAt[key] = now
            state.tombstones.removeValue(forKey: key)
            changed = true
        }

        for itemID in old.keys where new[itemID] == nil {
            let key = SyncKey.make(kind, itemID)
            state.entityModifiedAt.removeValue(forKey: key)
            state.tombstones[key] = now
            changed = true
        }
        return changed
    }
}
