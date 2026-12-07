import Testing
@testable import AssetLedgerCore

@Suite("Pre-earnings engine")
struct PreEarningsTests {
    private let config = PreEarnings.toConfig(PreEarningsInputs())

    @Test func defaultModelMatchesPosition() {
        let model = PreEarnings.buildModel(config)
        #expect(model.sold == 3_000)
        #expect(model.remain == 7_000)
        #expect(model.buyQty == 3_000)
        #expect(abs(model.mEff - 0.10) < 1e-9)
        #expect(model.post == 16_500)
        #expect(model.finalQty == 10_000)
        #expect(abs(model.exitUnit - 15_000 * (1 - 0.0015 - 0.001)) < 1e-6)
    }

    @Test func lotRoundingAndWeightSizing() {
        #expect(PreEarnings.lotQty(2_550, true) == 2_500)
        #expect(PreEarnings.lotQty(2_550, false) == 2_550)

        var input = PreEarningsInputs()
        input.nav = 1_000_000_000
        input.targetWeightPct = 10
        input.mode = .weight
        let weighted = PreEarnings.buildModel(PreEarnings.toConfig(input))
        #expect(weighted.sold > 0)
        #expect(weighted.sold <= input.shares)
        #expect(weighted.sold.truncatingRemainder(dividingBy: 100) == 0)
    }

    @Test func weightModeFallsBackWhenNavIsTooSmall() {
        var input = PreEarningsInputs()
        input.nav = 1
        input.mode = .weight
        let model = PreEarnings.buildModel(PreEarnings.toConfig(input))
        #expect(model.wNote == .weightUnavailable)
        #expect(model.sold == PreEarnings.soldQty(config, config.s))
    }

    @Test func scenarioWeightsNormalise() {
        var input = PreEarningsInputs()
        input.scenarios = [
            ScenarioInput(movePct: 5, probability: 1),
            ScenarioInput(movePct: 0, probability: 1),
            ScenarioInput(movePct: -5, probability: 2),
        ]
        let set = PreEarnings.buildScenarioSet(PreEarnings.toConfig(input))
        #expect(abs(set.rows.map(\.weight).reduce(0, +) - 1) < 1e-9)
        #expect(abs(set.rows[2].weight - 0.5) < 1e-9)
    }

    @Test func breakEvenEqualsNetExitPrice() {
        let model = PreEarnings.buildModel(config)
        let be = PreEarnings.breakEven(config, model)
        #expect(be.be1 == model.exitUnit)
        #expect(be.be2 != nil)
    }

    @Test func trimSuggestionHonoursMaximumLoss() {
        var input = PreEarningsInputs()
        input.maxLoss = 1_000_000
        input.movePct = -20
        let config = PreEarnings.toConfig(input)
        let model = PreEarnings.buildModel(config)
        let suggestion = PreEarnings.suggestTrim(config, model)
        switch suggestion.kind {
        case .suggest:
            let shares = suggestion.requiredShares ?? 0
            #expect(shares > 0)
            #expect(shares <= config.N)
        default:
            Issue.record("Expected a trim suggestion")
        }
    }

    @Test func heatmapAndLockTablesHaveExpectedShape() {
        let model = PreEarnings.buildModel(config)
        let set = PreEarnings.buildScenarioSet(config)
        let heat = PreEarnings.buildHeatmap(config, set, .cover)
        #expect(heat.cols.count == 9)
        #expect(heat.rows.count == 11)
        #expect(heat.rows.allSatisfy { $0.values.count == 9 })

        let locks = PreEarnings.buildLockTables(config, model)
        #expect(locks.down.count == 5)
        #expect(locks.up.count == 5)
        #expect(locks.down[0].price < config.P)
        #expect(locks.up[0].price > config.P)
    }

    @Test func sensitivityMarksSelectedRow() {
        let model = PreEarnings.buildModel(config)
        let rows = PreEarnings.buildSensitivity(config, model)
        #expect(rows.count == 10)
        #expect(rows.first?.selected == true)
        #expect(rows.dropFirst().allSatisfy { !$0.selected })
    }

    @Test func hugeInputsDoNotTrapOrDuplicateRowIDs() {
        var input = PreEarningsInputs()
        input.shares = 1e20
        input.cost = 1e20
        input.price = 1e20
        input.nav = 1e20
        input.postPrice = 1e20
        input.tPlus = 1e20
        let config = PreEarnings.toConfig(input)
        let model = PreEarnings.buildModel(config)
        let rows = PreEarnings.buildSensitivity(config, model)
        #expect(rows.count == 10)
        #expect(Set(rows.map(\.id)).count == rows.count)
        #expect(PreEarnings.buildModel(config).sold.isFinite)
        #expect(config.tPlus <= 60)
        #expect(config.N <= 1e12)
        #expect(config.P <= 1e15)
        _ = PreEarnings.buildLockTables(config, model)
    }

    @Test func nonFiniteInputsAreBounded() {
        var input = PreEarningsInputs()
        input.shares = .infinity
        input.cost = .nan
        input.price = .infinity
        input.nav = .nan
        input.maxLoss = .infinity
        input.feePct = .infinity
        input.taxPct = .nan
        input.lambda = .infinity
        input.scenarios[0].probability = .infinity

        let config = PreEarnings.toConfig(input)
        #expect(config.N == 0)
        #expect(config.C == 0)
        #expect(config.P == 0)
        #expect(config.NAV == 0)
        #expect(config.maxLoss == 0)
        #expect(config.fee == 0)
        #expect(config.tax == 0)
        #expect(config.lambda == 0)
        #expect(config.scenarios.allSatisfy { $0.probability.isFinite })
        _ = PreEarnings.buildModel(config)
    }

    @Test func portfolioTotalsSumHoldings() {
        let holdings = [
            PreEarningsHolding(
                id: "a", ticker: "FPT", shares: 1_000, cost: 100_000, price: 120_000,
                sellPct: 30, coverPct: 100, movePct: nil
            ),
            PreEarningsHolding(
                id: "b", ticker: "PVT", shares: 2_000, cost: 18_000, price: 19_000,
                sellPct: 50, coverPct: 0, movePct: -10
            ),
        ]
        let summary = PreEarningsPortfolio.build(config: config, holdings: holdings, commonMove: -7)
        #expect(summary.rows.count == 2)
        #expect(summary.totals.value == 1_000 * 120_000 + 2_000 * 19_000)
        #expect(summary.shocks.count == 8)
        let summed = summary.rows.reduce(0.0) { $0 + $1.outcome.dHold }
        #expect(abs(summary.totals.dHold - summed) < 1e-6)
    }
}
