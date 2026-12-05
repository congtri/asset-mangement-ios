import Testing
@testable import AssetLedgerCore

@Suite("Ledger math")
struct LedgerMathTests {
    private func asset(
        _ name: String,
        group: AssetGroup = .cash,
        value: Int,
        archived: Bool = false,
        quantity: Double? = nil,
        buyPrice: Int? = nil,
        buyTotal: Int? = nil,
        shopBuyPrice: Int? = nil,
        priceKind: PriceKind? = nil
    ) -> Asset {
        Asset(
            name: name,
            group: group,
            value: value,
            quantity: quantity,
            buyPrice: buyPrice,
            buyTotal: buyTotal,
            shopBuyPrice: shopBuyPrice,
            priceKind: priceKind,
            archived: archived
        )
    }

    @Test func totalsIgnoreArchivedAssets() {
        let assets = [
            asset("Cash", group: .cash, value: 30_000_000),
            asset("Old cash", group: .cash, value: 9_000_000, archived: true),
            asset("Gold", group: .gold, value: 100_000_000),
        ]
        let totals = LedgerMath.totalsOf(assets)
        #expect(totals.total == 130_000_000)
        #expect(totals.groups[.cash] == 30_000_000)
        #expect(totals.groups[.gold] == 100_000_000)
    }

    @Test func balanceSheetSubtractsLiabilities() {
        let assets = [asset("Cash", value: 200_000_000)]
        let liabilities = [Liability(name: "Loan", term: .longTerm, amount: 75_000_000)]
        let sheet = LedgerMath.balanceSheetOf(assets: assets, liabilities: liabilities)
        #expect(sheet.assets.total == 200_000_000)
        #expect(sheet.liabilities == 75_000_000)
        #expect(sheet.netWorth == 125_000_000)
    }

    @Test func allocationShares() {
        let assets = [
            asset("Cash", group: .cash, value: 25_000_000),
            asset("Gold", group: .gold, value: 75_000_000),
        ]
        let slices = LedgerMath.allocationOf(LedgerMath.totalsOf(assets))
        #expect(slices.first { $0.group == .cash }?.share == 0.25)
        #expect(slices.first { $0.group == .gold }?.share == 0.75)
        #expect(slices.first { $0.group == .stocks }?.share == 0)
    }

    @Test func gainLossPrefersBuyTotalAndGoldBuyBack() {
        let gold = asset(
            "Gold",
            group: .gold,
            value: 103_600_000,
            quantity: 8,
            buyPrice: 15_616_250,
            buyTotal: 124_930_000,
            shopBuyPrice: 12_950_000,
            priceKind: .gold
        )
        #expect(gold.realisableValue == 103_600_000)
        #expect(gold.gainLoss?.cost == 124_930_000)
        #expect(gold.gainLoss?.current == 103_600_000)
        #expect(gold.gainLoss?.delta == -21_330_000)
    }

    @Test func snapshotsSortAndComputeTotals() {
        let assets = [asset("Cash", value: 100_000_000)]
        let q1 = LedgerMath.buildSnapshot(assets: assets, period: "2025-Q1", origin: .captured)
        let q2 = LedgerMath.buildSnapshot(
            assets: assets,
            period: "2025-Q2",
            origin: .manual,
            liabilities: 20_000_000
        )
        #expect(q1.total == 100_000_000)
        #expect(q2.total == 80_000_000)
        #expect(LedgerMath.sortSnapshots([q2, q1]).map(\.period) == ["2025-Q1", "2025-Q2"])
        #expect(LedgerMath.previousSnapshot([q2, q1], period: "2025-Q2")?.period == "2025-Q1")
    }

    @Test func flowsAndBridge() {
        let activities = [
            Activity(date: "2025-02-01", type: .income, amount: 50_000_000),
            Activity(date: "2025-02-02", type: .expense, amount: 10_000_000),
            Activity(date: "2025-02-03", type: .interestPaid, amount: 2_000_000),
            Activity(date: "2025-02-04", type: .dividend, amount: 3_000_000),
            Activity(date: "2025-02-05", type: .principalRepaid, amount: 5_000_000),
        ]
        let flows = LedgerMath.flowsBetween(activities, start: "2025-01-01", end: "2025-03-31")
        #expect(flows.income == 50_000_000)
        #expect(flows.expenses == 10_000_000)
        #expect(flows.interestPaid == 2_000_000)
        #expect(flows.passiveIncome == 3_000_000)
        #expect(flows.principalRepaid == 5_000_000)

        let bridge = LedgerMath.buildBridge(previousTotal: 100_000_000, currentTotal: 145_000_000, flows: flows)
        #expect(bridge.savings == 38_000_000)
        #expect(bridge.change == 45_000_000)
        #expect(bridge.valuationAndOther == 4_000_000)
    }
}
