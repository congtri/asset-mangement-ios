import Testing
@testable import AssetLedgerCore

@Suite("Portfolio risk")
struct PortfolioRiskTests {
    private let assets: [Asset] = [
        Asset(name: "Cash", group: .cash, value: 200_000_000),
        Asset(
            name: "FPT", group: .stocks, value: 300_000_000,
            quantity: 2_000, unitPrice: 150_000, symbol: "FPT", sector: "Technology"
        ),
        Asset(
            name: "VCB", group: .stocks, value: 200_000_000,
            quantity: 4_000, unitPrice: 50_000, symbol: "VCB", sector: "Banking"
        ),
        Asset(name: "Archive", group: .stocks, value: 50_000_000, archived: true),
    ]
    private let liabilities = [Liability(name: "Loan", term: .longTerm, amount: 100_000_000)]

    @Test func summaryComputesConcentration() {
        let summary = PortfolioRisk.summary(assets: assets, liabilities: liabilities)
        #expect(summary.totalAssets == 700_000_000)
        #expect(summary.netWorth == 600_000_000)
        #expect(summary.stockValue == 500_000_000)
        #expect(summary.tickers.count == 2)
        #expect(summary.tickers.first?.label == "FPT")
        #expect(summary.tickers.first?.value == 300_000_000)
        #expect(abs((summary.tickers.first?.shareOfStocks ?? 0) - 0.6) < 1e-9)
        #expect(summary.sectors.map(\.label) == ["Technology", "Banking"])
    }

    @Test func unclassifiedSectorIsGrouped() {
        let summary = PortfolioRisk.summary(
            assets: [Asset(name: "ABC", group: .stocks, value: 10_000_000, symbol: "ABC")],
            liabilities: []
        )
        #expect(summary.sectors.first?.label == PortfolioRisk.unclassified)
        #expect(summary.sectors.first?.shareOfStocks == 1)
    }

    @Test func stressTestOnlyChangesStocks() throws {
        let summary = PortfolioRisk.summary(assets: assets, liabilities: liabilities)
        let stress = try PortfolioRisk.stressTest(summary, priceChangePercent: -20)
        #expect(stress.impact == -100_000_000)
        #expect(stress.projectedStockValue == 400_000_000)
        #expect(stress.projectedNetWorth == 500_000_000)
    }

    @Test func stressTestRejectsOutOfRange() {
        let summary = PortfolioRisk.summary(assets: assets, liabilities: liabilities)
        #expect(throws: StressTestError.self) {
            try PortfolioRisk.stressTest(summary, priceChangePercent: -101)
        }
        #expect(throws: StressTestError.self) {
            try PortfolioRisk.stressTest(summary, priceChangePercent: 101)
        }
    }
}
