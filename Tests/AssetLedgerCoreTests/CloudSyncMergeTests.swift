import Foundation
import Testing
@testable import AssetLedgerCore

@Suite("Cloud sync merge")
struct CloudSyncMergeTests {
    private func asset(_ id: String, value: Int, updatedAt: String) -> Asset {
        Asset(id: id, name: id, group: .cash, value: value, updatedAt: updatedAt)
    }

    private func document(
        revision: String,
        deviceId: String,
        assets: [Asset],
        liabilities: [Liability] = [],
        activities: [Activity] = [],
        snapshots: [Snapshot] = [],
        modified: [String: String],
        tombstones: [String: String] = [:]
    ) -> SyncDocument {
        SyncDocument(
            revision: revision,
            modifiedAt: "2026-01-01T00:00:00.000Z",
            deviceId: deviceId,
            assets: assets,
            liabilities: liabilities,
            activities: activities,
            snapshots: snapshots,
            entityModifiedAt: modified,
            tombstones: tombstones
        )
    }

    @Test func newestEntityWins() {
        let local = document(
            revision: "r-local",
            deviceId: "device-a",
            assets: [asset("a1", value: 100, updatedAt: "t1")],
            modified: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )
        let remote = document(
            revision: "r-remote",
            deviceId: "device-b",
            assets: [asset("a1", value: 200, updatedAt: "t2")],
            modified: ["asset:a1": "2026-01-02T00:00:00.000Z"]
        )

        let merged = SyncMerge.merge(local: local, remote: remote)
        #expect(merged.assets.first?.value == 200)
        #expect(merged.entityModifiedAt["asset:a1"] == "2026-01-02T00:00:00.000Z")
    }

    @Test func localNewestIsPreserved() {
        let local = document(
            revision: "r-local",
            deviceId: "device-a",
            assets: [asset("a1", value: 300, updatedAt: "t3")],
            modified: ["asset:a1": "2026-01-03T00:00:00.000Z"]
        )
        let remote = document(
            revision: "r-remote",
            deviceId: "device-b",
            assets: [asset("a1", value: 100, updatedAt: "t1")],
            modified: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )

        let merged = SyncMerge.merge(local: local, remote: remote)
        #expect(merged.assets.first?.value == 300)
    }

    @Test func deletionWinsTimestampTie() {
        let local = document(
            revision: "r-local",
            deviceId: "device-a",
            assets: [],
            modified: [:],
            tombstones: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )
        let remote = document(
            revision: "r-remote",
            deviceId: "device-b",
            assets: [asset("a1", value: 100, updatedAt: "t1")],
            modified: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )

        let merged = SyncMerge.merge(local: local, remote: remote)
        #expect(merged.assets.isEmpty)
        #expect(merged.tombstones["asset:a1"] == "2026-01-01T00:00:00.000Z")
    }

    @Test func newerEditResurrectsDeletedEntity() {
        let local = document(
            revision: "r-local",
            deviceId: "device-a",
            assets: [],
            modified: [:],
            tombstones: ["asset:a1": "2026-01-01T00:00:00.000Z"]
        )
        let remote = document(
            revision: "r-remote",
            deviceId: "device-b",
            assets: [asset("a1", value: 500, updatedAt: "t2")],
            modified: ["asset:a1": "2026-01-02T00:00:00.000Z"]
        )

        let merged = SyncMerge.merge(local: local, remote: remote)
        #expect(merged.assets.first?.value == 500)
        #expect(merged.tombstones["asset:a1"] == nil)
    }

    @Test func snapshotsAreDeduplicatedByPeriod() {
        let older = Snapshot(
            id: "s-old",
            period: "2026-Q4",
            groups: GroupTotals(),
            total: 10,
            origin: .manual,
            createdAt: "2026-01-01T00:00:00.000Z"
        )
        let newer = Snapshot(
            id: "s-new",
            period: "2026-Q4",
            groups: GroupTotals(),
            total: 20,
            origin: .captured,
            createdAt: "2026-01-02T00:00:00.000Z"
        )
        let local = document(
            revision: "r-local",
            deviceId: "device-a",
            assets: [],
            snapshots: [older],
            modified: ["snapshot:s-old": "2026-01-01T00:00:00.000Z"]
        )
        let remote = document(
            revision: "r-remote",
            deviceId: "device-b",
            assets: [],
            snapshots: [newer],
            modified: ["snapshot:s-new": "2026-01-02T00:00:00.000Z"]
        )

        let merged = SyncMerge.merge(local: local, remote: remote)
        #expect(merged.snapshots.count == 1)
        #expect(merged.snapshots.first?.id == "s-new")
    }

    @Test func fractionalTimestampsCompareAsInstants() {
        let local = document(
            revision: "r-local",
            deviceId: "device-a",
            assets: [asset("a1", value: 100, updatedAt: "2026-01-01T00:00:00Z")],
            modified: ["asset:a1": "2026-01-01T00:00:00Z"]
        )
        let remote = document(
            revision: "r-remote",
            deviceId: "device-b",
            assets: [asset("a1", value: 200, updatedAt: "2026-01-01T00:00:00.500Z")],
            modified: ["asset:a1": "2026-01-01T00:00:00.500Z"]
        )

        let merged = SyncMerge.merge(local: local, remote: remote)
        #expect(merged.assets.first?.value == 200)
    }

    @Test func documentRoundTripsThroughJSON() throws {
        let original = document(
            revision: "r1",
            deviceId: "device-a",
            assets: [asset("a1", value: 100, updatedAt: "t1")],
            modified: ["asset:a1": "t1"],
            tombstones: ["asset:gone": "t2"]
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(SyncDocument.self, from: data)
        #expect(decoded == original)
    }
}

@Suite("Cloud sync tracker")
struct CloudSyncTrackerTests {
    private func asset(_ id: String, value: Int, updatedAt: String) -> Asset {
        Asset(id: id, name: id, group: .cash, value: value, updatedAt: updatedAt)
    }

    @Test func observesInsertUpdateAndDelete() {
        var state = SyncTracker.makeState(
            data: LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        )
        let previous = LedgerData(assets: [
            asset("a1", value: 100, updatedAt: "t1"),
            asset("a2", value: 200, updatedAt: "t1"),
        ])
        let current = LedgerData(assets: [
            asset("a1", value: 150, updatedAt: "t3"),
            asset("a3", value: 300, updatedAt: "t3"),
        ])

        let changed = SyncTracker.observe(
            previous: previous,
            current: current,
            state: &state,
            at: "2026-01-03T00:00:00.000Z"
        )

        #expect(changed)
        #expect(state.entityModifiedAt["asset:a1"] == "2026-01-03T00:00:00.000Z")
        #expect(state.entityModifiedAt["asset:a3"] == "2026-01-03T00:00:00.000Z")
        #expect(state.tombstones["asset:a2"] == "2026-01-03T00:00:00.000Z")
        #expect(state.localDirty)
    }

    @Test func ignoresUnchangedFinancialDataAndQuotes() {
        let data = LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        var state = SyncTracker.makeState(data: data)
        let changed = SyncTracker.observe(previous: data, current: data, state: &state, at: "t9")
        #expect(!changed)
    }

    @Test func restoreResetsBaselineWithoutTombstones() {
        var state = SyncTracker.makeState(
            data: LedgerData(assets: [
                asset("a1", value: 100, updatedAt: "t1"),
                asset("a2", value: 200, updatedAt: "t1"),
            ])
        )
        state.tombstones["asset:a2"] = "t2"

        let restored = LedgerData(assets: [asset("a2", value: 250, updatedAt: "t0")])
        SyncTracker.resetAfterRestore(restored, state: &state)

        #expect(state.tombstones.isEmpty)
        #expect(state.entityModifiedAt["asset:a2"] == "t0")
        #expect(state.entityModifiedAt["asset:a1"] == nil)
        #expect(state.localDirty)
    }

    @Test func eraseAllCreatesTombstonesForEverything() {
        let data = LedgerData(assets: [asset("a1", value: 100, updatedAt: "t1")])
        var state = SyncTracker.makeState(data: data)

        SyncTracker.resetAfterEraseAll(previous: data, state: &state, at: "t9")

        #expect(state.tombstones["asset:a1"] == "t9")
        #expect(state.entityModifiedAt["asset:a1"] == nil)
        #expect(state.localDirty)
    }
}
