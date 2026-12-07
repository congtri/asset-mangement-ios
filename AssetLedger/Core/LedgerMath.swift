import Foundation

struct GainLoss: Equatable, Sendable {
    var cost: Int
    var current: Int
    var delta: Int
    var percent: Double
}

struct Totals: Equatable, Sendable {
    var total: Int
    var groups: [AssetGroup: Int]

    static let zero = Totals(total: 0, groups: Dictionary(uniqueKeysWithValues: AssetGroup.allCases.map { ($0, 0) }))
}

struct BalanceSheet: Equatable, Sendable {
    var assets: Totals
    var liabilities: Int
    var netWorth: Int
}

struct AllocationSlice: Identifiable, Equatable, Sendable {
    var group: AssetGroup
    var value: Int
    var share: Double

    var id: AssetGroup { group }
}

struct Flows: Equatable, Sendable {
    var income: Int = 0
    var expenses: Int = 0
    var interestPaid: Int = 0
    var passiveIncome: Int = 0
    var principalRepaid: Int = 0
}

struct Bridge: Equatable, Sendable {
    var flows: Flows
    var savings: Int
    var change: Int?
    var valuationAndOther: Int?
}

enum LedgerMath {
    static func activeAssets(_ assets: [Asset]) -> [Asset] {
        assets.filter { !$0.archived }
    }

    static func totalsOf(_ assets: [Asset]) -> Totals {
        var groups = Dictionary(uniqueKeysWithValues: AssetGroup.allCases.map { ($0, 0) })
        for asset in assets where !asset.archived {
            groups[asset.group, default: 0] += asset.value
        }
        return Totals(total: groups.values.reduce(0, +), groups: groups)
    }

    static func totalLiabilitiesOf(_ liabilities: [Liability]) -> Int {
        liabilities.reduce(0) { $0 + $1.amount }
    }

    static func balanceSheetOf(assets: [Asset], liabilities: [Liability]) -> BalanceSheet {
        let totals = totalsOf(assets)
        let debt = totalLiabilitiesOf(liabilities)
        return BalanceSheet(assets: totals, liabilities: debt, netWorth: totals.total - debt)
    }

    static func allocationOf(_ totals: Totals) -> [AllocationSlice] {
        AssetGroup.allCases.map { group in
            let value = totals.groups[group] ?? 0
            return AllocationSlice(
                group: group,
                value: value,
                share: totals.total > 0 ? Double(max(0, value)) / Double(totals.total) : 0
            )
        }
    }

    static func flowsBetween(_ activities: [Activity], start: String, end: String) -> Flows {
        var flows = Flows()
        for activity in activities where activity.date >= start && activity.date <= end {
            switch activity.type {
            case .income: flows.income += activity.amount
            case .expense: flows.expenses += activity.amount
            case .interestPaid: flows.interestPaid += activity.amount
            case .dividend, .interestReceived: flows.passiveIncome += activity.amount
            case .principalRepaid: flows.principalRepaid += activity.amount
            }
        }
        return flows
    }

    static func buildBridge(previousTotal: Int?, currentTotal: Int, flows: Flows) -> Bridge {
        let savings = flows.income - flows.expenses - flows.interestPaid
        guard let previousTotal else {
            return Bridge(flows: flows, savings: savings, change: nil, valuationAndOther: nil)
        }
        let change = currentTotal - previousTotal
        return Bridge(
            flows: flows,
            savings: savings,
            change: change,
            valuationAndOther: change - savings - flows.passiveIncome
        )
    }

    static func buildSnapshot(
        assets: [Asset],
        period: String,
        origin: SnapshotOrigin,
        liabilities: Int? = nil,
        note: String? = nil,
        now: Date = Date(),
        id: String = UUID().uuidString.lowercased()
    ) -> Snapshot {
        let totals = totalsOf(assets)
        let groups = GroupTotals(totals.groups)
        return Snapshot(
            id: id,
            period: period,
            groups: groups,
            liabilities: liabilities,
            total: totals.total - (liabilities ?? 0),
            origin: origin,
            note: note,
            createdAt: ISO8601DateFormatter().string(from: now)
        )
    }

    static func snapshotTotal(_ snapshot: Snapshot) -> Int {
        snapshotAssetsTotal(snapshot) - (snapshot.liabilities ?? 0)
    }

    static func snapshotAssetsTotal(_ snapshot: Snapshot) -> Int {
        snapshot.groups.total
    }

    static func sortSnapshots(_ snapshots: [Snapshot]) -> [Snapshot] {
        snapshots.sorted {
            let left = Periods.snapshotEndDate($0.period)
            let right = Periods.snapshotEndDate($1.period)
            if left != right { return left < right }
            if $0.period != $1.period { return $0.period < $1.period }
            return $0.createdAt < $1.createdAt
        }
    }

    static func previousSnapshot(_ snapshots: [Snapshot], period: String) -> Snapshot? {
        let sorted = sortSnapshots(snapshots)
        if let index = sorted.firstIndex(where: { $0.period == period }) {
            return index > 0 ? sorted[index - 1] : nil
        }
        let target = Periods.snapshotEndDate(period)
        return sorted.last { Periods.snapshotEndDate($0.period) < target }
    }

    static func latestSnapshot(_ snapshots: [Snapshot]) -> Snapshot? {
        sortSnapshots(snapshots).last
    }

    static func gainLossOf(asset: Asset, currentValue: Int? = nil) -> GainLoss? {
        guard let quantity = asset.quantity, quantity > 0 else { return nil }
        let cost: Int
        if let buyTotal = asset.buyTotal, buyTotal > 0 {
            cost = buyTotal
        } else {
            let buyPrice = asset.buyPrice ?? 0
            guard buyPrice > 0, let computedCost = Money.safeInt(quantity * Double(buyPrice)) else { return nil }
            cost = computedCost
        }
        guard cost > 0 else { return nil }
        let current = currentValue ?? asset.value
        let delta = current - cost
        return GainLoss(cost: cost, current: current, delta: delta, percent: Double(delta) / Double(cost))
    }

    static func totalGainLoss(_ assets: [Asset]) -> GainLoss? {
        var cost = 0
        var current = 0
        var counted = 0
        for asset in assets {
            guard let gain = asset.gainLoss else { continue }
            cost += gain.cost
            current += gain.current
            counted += 1
        }
        guard counted > 0, cost > 0 else { return nil }
        let delta = current - cost
        return GainLoss(cost: cost, current: current, delta: delta, percent: Double(delta) / Double(cost))
    }

    static func quarterRange(for period: String) -> (start: String, end: String)? {
        guard let start = Periods.periodStart(period),
              let end = Periods.periodEnd(period) else { return nil }
        return (start, end)
    }
}
