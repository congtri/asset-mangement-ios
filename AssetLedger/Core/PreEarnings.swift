import Foundation

// MARK: - Inputs

enum TrimMode: String, Codable, Sendable {
    case pct
    case weight
}

struct ScenarioInput: Codable, Equatable, Hashable, Sendable {
    var movePct: Double
    var probability: Double
}

struct PreEarningsInputs: Codable, Equatable, Sendable {
    var shares: Double = 10_000
    var cost: Double = 15_000
    var price: Double = 15_000
    var nav: Double = 0
    var sellPct: Double = 30
    var mode: TrimMode = .pct
    var targetWeightPct: Double = 15
    var lot: Bool = true
    var coverPct: Double = 100
    var maxLoss: Double = 10_000_000
    var movePct: Double = 10
    var postPrice: Double = 0
    var afterPct: Double = 0
    var sellPrice: Double = 0
    var coverPrice: Double = 0
    var feePct: Double = 0.15
    var taxPct: Double = 0.1
    var bandPct: Double = 7
    var tPlus: Double = 2
    var fillPct: Double = 10
    var scenarios: [ScenarioInput] = [
        ScenarioInput(movePct: 7, probability: 30),
        ScenarioInput(movePct: 0, probability: 40),
        ScenarioInput(movePct: -7, probability: 30),
    ]
    var lambda: Double = 2

    enum CodingKeys: String, CodingKey {
        case shares, cost, price, nav, sellPct, mode, targetWeightPct, lot, coverPct,
             maxLoss, movePct, postPrice, afterPct, sellPrice, coverPrice, feePct,
             taxPct, bandPct, tPlus, fillPct, scenarios, lambda
    }
}

extension PreEarningsInputs {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = PreEarningsInputs()
        shares = try container.decodeIfPresent(Double.self, forKey: .shares) ?? fallback.shares
        cost = try container.decodeIfPresent(Double.self, forKey: .cost) ?? fallback.cost
        price = try container.decodeIfPresent(Double.self, forKey: .price) ?? fallback.price
        nav = try container.decodeIfPresent(Double.self, forKey: .nav) ?? fallback.nav
        sellPct = try container.decodeIfPresent(Double.self, forKey: .sellPct) ?? fallback.sellPct
        mode = try container.decodeIfPresent(TrimMode.self, forKey: .mode) ?? fallback.mode
        targetWeightPct = try container.decodeIfPresent(Double.self, forKey: .targetWeightPct) ?? fallback.targetWeightPct
        lot = try container.decodeIfPresent(Bool.self, forKey: .lot) ?? fallback.lot
        coverPct = try container.decodeIfPresent(Double.self, forKey: .coverPct) ?? fallback.coverPct
        maxLoss = try container.decodeIfPresent(Double.self, forKey: .maxLoss) ?? fallback.maxLoss
        movePct = try container.decodeIfPresent(Double.self, forKey: .movePct) ?? fallback.movePct
        postPrice = try container.decodeIfPresent(Double.self, forKey: .postPrice) ?? fallback.postPrice
        afterPct = try container.decodeIfPresent(Double.self, forKey: .afterPct) ?? fallback.afterPct
        sellPrice = try container.decodeIfPresent(Double.self, forKey: .sellPrice) ?? fallback.sellPrice
        coverPrice = try container.decodeIfPresent(Double.self, forKey: .coverPrice) ?? fallback.coverPrice
        feePct = try container.decodeIfPresent(Double.self, forKey: .feePct) ?? fallback.feePct
        taxPct = try container.decodeIfPresent(Double.self, forKey: .taxPct) ?? fallback.taxPct
        bandPct = try container.decodeIfPresent(Double.self, forKey: .bandPct) ?? fallback.bandPct
        tPlus = try container.decodeIfPresent(Double.self, forKey: .tPlus) ?? fallback.tPlus
        fillPct = try container.decodeIfPresent(Double.self, forKey: .fillPct) ?? fallback.fillPct
        lambda = try container.decodeIfPresent(Double.self, forKey: .lambda) ?? fallback.lambda
        let decoded = try container.decodeIfPresent([ScenarioInput].self, forKey: .scenarios) ?? fallback.scenarios
        if decoded.count >= 3 {
            scenarios = Array(decoded.prefix(3))
        } else {
            var padded = decoded
            while padded.count < 3 {
                padded.append(fallback.scenarios[padded.count])
            }
            scenarios = padded
        }
    }
}

// MARK: - Config and results

struct PreEarningsConfig: Sendable {
    struct Scenario: Sendable {
        var move: Double
        var probability: Double
    }

    var N: Double
    var C: Double
    var P: Double
    var NAV: Double
    var s: Double
    var mode: TrimMode
    var targetW: Double
    var lot: Bool
    var cov: Double
    var maxLoss: Double
    var m: Double
    var postIn: Double
    var aft: Double
    var sellPx: Double
    var coverPx: Double
    var fee: Double
    var tax: Double
    var band: Double
    var tPlus: Double
    var fill: Double
    var lambda: Double
    var scenarios: [Scenario]
}

struct EvalSold: Equatable, Sendable {
    var price: Double
    var sold: Double
    var remain: Double
    var buyQty: Double
    var finalQty: Double
    var proceeds: Double
    var buyCost: Double
    var hold: Double
    var no: Double
    var cv: Double
    var dHold: Double
    var dNo: Double
    var dCov: Double
    var vsNo: Double
    var vsCov: Double
    var holdPL: Double
}

enum WeightNote: Equatable, Sendable {
    case none
    case weightUnavailable
}

struct PreEarningsModel: Sendable {
    var price: Double
    var sold: Double
    var remain: Double
    var buyQty: Double
    var finalQty: Double
    var proceeds: Double
    var buyCost: Double
    var hold: Double
    var no: Double
    var cv: Double
    var dHold: Double
    var dNo: Double
    var dCov: Double
    var vsNo: Double
    var vsCov: Double
    var holdPL: Double
    var Ps: Double
    var post: Double
    var mEff: Double
    var wMode: Bool
    var wNote: WeightNote
    var exitUnit: Double
    var sEff: Double
    var Pc: Double
    var cash: Double
}

struct ScenarioRow: Identifiable, Equatable, Sendable {
    var move: Double
    var probability: Double
    var weight: Double
    var price: Double

    var id: Int { Int((move * 100).rounded()) }
}

struct ScenarioSet: Equatable, Sendable {
    var rows: [ScenarioRow]
    var total: Double
}

struct MvResult: Equatable, Sendable {
    var pct: Int
    var sold: Double
    var utility: Double
}

enum PStarResult: Equatable, Sendable {
    case zero
    case always
    case never
    case above(Double)
    case below(Double)
}

enum PStarKey: Sendable {
    case vsNo
    case vsCov
}

struct Ticks: Equatable, Sendable {
    var lo: Double
    var hi: Double
    var ticks: [Double]
}

struct SensitivityRow: Identifiable, Equatable, Sendable {
    var movePct: Double
    var selected: Bool
    var outcome: EvalSold

    var id: String { "\(selected ? "selected-" : "")\(movePct)" }
}

enum HeatMetric: String, CaseIterable, Identifiable, Sendable {
    case cover
    case trim
    case pct

    var id: String { rawValue }
}

struct HeatRow: Identifiable, Equatable, Sendable {
    var sellPct: Double
    var sold: Double
    var values: [Double]
    var ev: Double?

    var id: Int { Int(sellPct) }
}

struct Heatmap: Equatable, Sendable {
    var cols: [Double]
    var rows: [HeatRow]
    var maxAbs: Double
}

struct LockDownRow: Identifiable, Equatable, Sendable {
    var sessions: Int
    var price: Double
    var dHold: Double
    var dNo: Double
    var vs: Double
    var stuckHold: Double
    var stuckTrim: Double

    var id: Int { sessions }
}

struct LockUpRow: Identifiable, Equatable, Sendable {
    var sessions: Int
    var price: Double
    var dHold: Double
    var dNo: Double
    var dCov: Double
    var vs: Double
    var unfilled: Double

    var id: Int { sessions }
}

struct LockTables: Equatable, Sendable {
    var down: [LockDownRow]
    var up: [LockUpRow]
    var lockLoss: Double
    var lockPct: Double
}

enum TrimSuggestionKind: Sendable {
    case disabled
    case noDrop
    case withinLimit
    case costTooHigh
    case unreachable
    case suggest
}

struct TrimSuggestion: Sendable {
    var kind: TrimSuggestionKind
    var lossAtPost: Double
    var maxLoss: Double
    var lossAtAll: Double?
    var requiredPct: Double?
    var requiredShares: Double?
}

struct BreakEven: Equatable, Sendable {
    var be1: Double?
    var be2: Double?
    var bePc: Double?
}

struct ExitComparison: Equatable, Sendable {
    var holdUnit: Double
    var exitUnit: Double
    var holdValue: Double
    var exitValue: Double
    var holdPL: Double
    var exitPL: Double
    var holdPct: Double
    var exitPct: Double
}

// MARK: - Engine

enum PreEarnings {
    /// A finite, non-negative value capped to a broad but safe maximum.
    private static func nonNegative(_ value: Double, max upper: Double) -> Double {
        guard value.isFinite else { return 0 }
        return Swift.min(Swift.max(0, value), upper)
    }

    static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        guard value.isFinite else { return lower }
        return Swift.min(upper, Swift.max(lower, value))
    }

    static func toConfig(_ input: PreEarningsInputs) -> PreEarningsConfig {
        PreEarningsConfig(
            N: nonNegative(input.shares, max: 1e12),
            C: nonNegative(input.cost, max: 1e15),
            P: nonNegative(input.price, max: 1e15),
            NAV: nonNegative(input.nav, max: 1e15),
            s: clamp(input.sellPct / 100, 0, 1),
            mode: input.mode,
            targetW: clamp(input.targetWeightPct / 100, 0, 1),
            lot: input.lot,
            cov: clamp(input.coverPct / 100, 0, 1),
            maxLoss: nonNegative(input.maxLoss, max: 1e15),
            m: clamp(input.movePct / 100, -0.99, 1),
            postIn: nonNegative(input.postPrice, max: 1e15),
            aft: clamp(input.afterPct / 100, -0.99, 1),
            sellPx: nonNegative(input.sellPrice, max: 1e15),
            coverPx: nonNegative(input.coverPrice, max: 1e15),
            fee: clamp(input.feePct, 0, 100) / 100,
            tax: clamp(input.taxPct, 0, 100) / 100,
            band: clamp((input.bandPct == 0 ? 7 : input.bandPct) / 100, 0.001, 0.5),
            tPlus: clamp(input.tPlus.rounded(), 0, 60),
            fill: clamp(input.fillPct / 100, 0, 1),
            lambda: nonNegative(input.lambda, max: 1e6),
            scenarios: input.scenarios.map {
                PreEarningsConfig.Scenario(
                    move: clamp($0.movePct / 100, -0.99, 1),
                    probability: clamp($0.probability, 0, 1e6)
                )
            }
        )
    }

    static func lotQty(_ value: Double, _ lot: Bool) -> Double {
        lot ? (value / 100 + 1e-9).rounded(.down) * 100 : value
    }

    static func soldQty(_ config: PreEarningsConfig, _ ratio: Double) -> Double {
        Swift.min(config.N, lotQty(config.N * ratio, config.lot))
    }

    /// Shares to sell so the stock weight after trimming does not exceed targetW.
    /// Returns nil when NAV is missing or smaller than the current stock value.
    static func soldByWeight(_ config: PreEarningsConfig) -> Double? {
        let N = config.N, P = config.P, NAV = config.NAV
        guard NAV > 0, NAV >= N * P else { return nil }
        let Ps = config.sellPx > 0 ? config.sellPx : P
        let d = P - Ps * (1 - config.fee - config.tax)
        let w = config.targetW
        let denominator = P - w * d
        if denominator <= 0 { return N }
        var quantity = (N * P - w * NAV) / denominator
        if quantity <= 0 { return 0 }
        quantity = Swift.min(N, quantity)
        if config.lot {
            quantity = Swift.min(N, (quantity / 100 - 1e-9).rounded(.up) * 100)
        }
        return quantity
    }

    static func evalSold(
        _ config: PreEarningsConfig,
        sold: Double,
        covRatio: Double,
        price: Double,
        coverPrice: Double = 0
    ) -> EvalSold {
        let Ps = config.sellPx > 0 ? config.sellPx : config.P
        let remain = config.N - sold
        let buyQty = lotQty(sold * covRatio, config.lot)
        let buyUnit = coverPrice > 0 ? coverPrice : price
        let proceeds = sold * Ps * (1 - config.fee - config.tax)
        let buyCost = buyQty * buyUnit * (1 + config.fee)
        let finalQty = remain + buyQty
        let hold = config.N * price
        let no = remain * price + proceeds
        let cv = finalQty * price + proceeds - buyCost
        return EvalSold(
            price: price,
            sold: sold,
            remain: remain,
            buyQty: buyQty,
            finalQty: finalQty,
            proceeds: proceeds,
            buyCost: buyCost,
            hold: hold,
            no: no,
            cv: cv,
            dHold: hold - config.N * config.P,
            dNo: no - config.N * config.P,
            dCov: cv - config.N * config.P,
            vsNo: no - hold,
            vsCov: cv - hold,
            holdPL: hold - config.N * config.C
        )
    }

    static func buildModel(_ config: PreEarningsConfig) -> PreEarningsModel {
        let N = config.N
        let P = config.P
        let Ps = config.sellPx > 0 ? config.sellPx : P
        var sold: Double
        var wMode = false
        var wNote = WeightNote.none

        if config.mode == .weight {
            if let weighted = soldByWeight(config) {
                sold = weighted
                wMode = true
            } else {
                sold = soldQty(config, config.s)
                wNote = .weightUnavailable
            }
        } else {
            sold = soldQty(config, config.s)
        }

        let post = config.postIn > 0 ? config.postIn : P * (1 + config.m)
        let mEff = P > 0 ? post / P - 1 : 0
        let outcome = evalSold(config, sold: sold, covRatio: config.cov, price: post, coverPrice: config.coverPx)
        let exitUnit = Ps * (1 - config.fee - config.tax)
        let buyUnit = config.coverPx > 0 ? config.coverPx : post

        return PreEarningsModel(
            price: outcome.price,
            sold: outcome.sold,
            remain: outcome.remain,
            buyQty: outcome.buyQty,
            finalQty: outcome.finalQty,
            proceeds: outcome.proceeds,
            buyCost: outcome.buyCost,
            hold: outcome.hold,
            no: outcome.no,
            cv: outcome.cv,
            dHold: outcome.dHold,
            dNo: outcome.dNo,
            dCov: outcome.dCov,
            vsNo: outcome.vsNo,
            vsCov: outcome.vsCov,
            holdPL: outcome.holdPL,
            Ps: Ps,
            post: post,
            mEff: mEff,
            wMode: wMode,
            wNote: wNote,
            exitUnit: exitUnit,
            sEff: N > 0 ? sold / N : 0,
            Pc: buyUnit,
            cash: outcome.proceeds - outcome.buyCost
        )
    }

    static func buildScenarioSet(_ config: PreEarningsConfig) -> ScenarioSet {
        let total = config.scenarios.reduce(0) { $0 + $1.probability }
        return ScenarioSet(
            rows: config.scenarios.map {
                ScenarioRow(
                    move: $0.move,
                    probability: $0.probability,
                    weight: total > 0 ? $0.probability / total : 0,
                    price: config.P * (1 + $0.move)
                )
            },
            total: total
        )
    }

    /// Mean-variance scan over sell ratios, using the probability scenarios.
    static func mvScan(_ config: PreEarningsConfig, _ set: ScenarioSet) -> MvResult? {
        let base = config.N * config.P
        guard base > 0, set.total > 0 else { return nil }

        var best: MvResult?
        for pct in 0...100 {
            let sold = soldQty(config, Double(pct) / 100)
            let outcomes = set.rows.map { evalSold(config, sold: sold, covRatio: 0, price: $0.price).dNo / base }
            let ev = zip(set.rows, outcomes).reduce(0) { $0 + $1.0.weight * $1.1 }
            let variance = zip(set.rows, outcomes).reduce(0) { $0 + $1.0.weight * pow($1.1 - ev, 2) }
            let utility = ev - (config.lambda / 2) * variance
            if best == nil || utility > (best?.utility ?? 0) + 1e-12 {
                best = MvResult(pct: pct, sold: sold, utility: utility)
            }
        }
        return best
    }

    private static func value(_ outcome: EvalSold, _ key: PStarKey) -> Double {
        key == .vsNo ? outcome.vsNo : outcome.vsCov
    }

    /// Probability of the bad scenario at which trimming starts beating holding.
    static func pStar(_ outcomes: [EvalSold], _ set: ScenarioSet, _ key: PStarKey) -> PStarResult {
        guard outcomes.count >= 3 else { return .zero }
        let worst = value(outcomes[2], key)
        let p0 = set.rows.first?.probability ?? 0
        let p1 = set.rows.count > 1 ? set.rows[1].probability : 0
        let base = p0 + p1 > 0
            ? (p0 * value(outcomes[0], key) + p1 * value(outcomes[1], key)) / (p0 + p1)
            : value(outcomes[1], key)

        if abs(worst) < 0.5, abs(base) < 0.5 { return .zero }
        if worst >= 0, base >= 0 { return .always }
        if worst <= 0, base <= 0 { return .never }
        return worst > 0 ? .above(base / (base - worst) * 100) : .below(base / (base - worst) * 100)
    }

    static func niceTicks(_ lower: Double, _ upper: Double) -> Ticks {
        var lo = lower
        var hi = upper
        if !lo.isFinite || !hi.isFinite || hi - lo < 1e-9 {
            lo = Swift.min(lo, 0) - 1
            hi = Swift.max(hi, 0) + 1
        }
        let raw = (hi - lo) / 4
        let magnitude = pow(10, floor(log10(raw)))
        let normalized = raw / magnitude
        let step = (normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10) * magnitude
        let a = floor(lo / step) * step
        let b = ceil(hi / step) * step
        var ticks: [Double] = []
        var value = a
        while value <= b + step / 2 {
            ticks.append(value)
            value += step
        }
        return Ticks(lo: a, hi: b, ticks: ticks)
    }

    static func buildSensitivity(_ config: PreEarningsConfig, _ model: PreEarningsModel) -> [SensitivityRow] {
        let moves = [model.mEff * 100, -15, -10, -7, -5, 0, 5, 7, 10, 15]
        return moves.enumerated().map { index, movePct in
            let price = index == 0 ? model.post : config.P * (1 + movePct / 100)
            return SensitivityRow(
                movePct: movePct,
                selected: index == 0,
                outcome: evalSold(config, sold: model.sold, covRatio: config.cov, price: price)
            )
        }
    }

    static func buildHeatmap(_ config: PreEarningsConfig, _ set: ScenarioSet, _ metric: HeatMetric) -> Heatmap {
        let cols: [Double] = [-15, -10, -7, -5, 0, 5, 7, 10, 15]
        let sellPcts: [Double] = [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]

        func pick(_ outcome: EvalSold) -> Double {
            switch metric {
            case .cover: return outcome.vsCov
            case .trim: return outcome.vsNo
            case .pct: return 0
            }
        }

        let rows = sellPcts.map { sellPct -> HeatRow in
            let sold = soldQty(config, sellPct / 100)
            let values = cols.map { col -> Double in
                let outcome = evalSold(config, sold: sold, covRatio: config.cov, price: config.P * (1 + col / 100))
                if metric == .pct {
                    let base = config.N * config.P
                    return base > 0 ? outcome.vsNo / base * 100 : 0
                }
                return pick(outcome)
            }
            let ev: Double? = set.total > 0
                ? set.rows.reduce(0) { sum, row in
                    sum + row.weight * pick(evalSold(config, sold: sold, covRatio: config.cov, price: row.price))
                }
                : nil
            return HeatRow(sellPct: sellPct, sold: sold, values: values, ev: ev)
        }

        var maxAbs = 0.0
        for row in rows {
            for value in row.values { maxAbs = Swift.max(maxAbs, abs(value)) }
            if let ev = row.ev { maxAbs = Swift.max(maxAbs, abs(ev)) }
        }
        return Heatmap(cols: cols, rows: rows, maxAbs: maxAbs)
    }

    static func buildLockTables(_ config: PreEarningsConfig, _ model: PreEarningsModel) -> LockTables {
        let N = config.N, P = config.P, b = config.band, f = config.fill, fee = config.fee
        let sessions = [1, 2, 3, 4, 5]
        let P1 = P * (1 + b)

        let down = sessions.map { count -> LockDownRow in
            let price = P * pow(1 - b, Double(count))
            let outcome = evalSold(config, sold: model.sold, covRatio: 0, price: price)
            return LockDownRow(
                sessions: count,
                price: price,
                dHold: outcome.dHold,
                dNo: outcome.dNo,
                vs: outcome.vsNo,
                stuckHold: N * price * (1 - f),
                stuckTrim: model.remain * price * (1 - f)
            )
        }

        let up = sessions.map { count -> LockUpRow in
            let price = P * pow(1 + b, Double(count))
            let cost = model.buyQty * (f * P1 + (1 - f) * price) * (1 + fee)
            let cv = model.finalQty * price + model.proceeds - cost
            return LockUpRow(
                sessions: count,
                price: price,
                dHold: N * price - N * P,
                dNo: model.remain * price + model.proceeds - N * P,
                dCov: cv - N * P,
                vs: cv - N * price,
                unfilled: model.buyQty * (1 - f)
            )
        }

        let lockSessions = config.tPlus
        let lockLoss = model.buyQty > 0 && lockSessions > 0
            ? model.buyQty * model.Pc * (1 - pow(1 - b, lockSessions))
            : 0

        return LockTables(
            down: down,
            up: up,
            lockLoss: lockLoss,
            lockPct: model.buyQty > 0 && lockSessions > 0
                ? (1 - pow(1 - b, lockSessions)) * 100
                : 0
        )
    }

    /// Minimum trim so the loss at the selected post-earnings price stays inside maxLoss.
    static func suggestTrim(_ config: PreEarningsConfig, _ model: PreEarningsModel) -> TrimSuggestion {
        let lossAtPost = Swift.max(0, config.N * (config.P - model.post))
        if config.maxLoss <= 0 {
            return TrimSuggestion(kind: .disabled, lossAtPost: lossAtPost, maxLoss: config.maxLoss)
        }
        if model.post >= config.P {
            return TrimSuggestion(kind: .noDrop, lossAtPost: lossAtPost, maxLoss: config.maxLoss)
        }
        if lossAtPost <= config.maxLoss {
            return TrimSuggestion(kind: .withinLimit, lossAtPost: lossAtPost, maxLoss: config.maxLoss)
        }

        let gainPerShare = model.exitUnit - model.post
        if gainPerShare <= 0 {
            return TrimSuggestion(kind: .costTooHigh, lossAtPost: lossAtPost, maxLoss: config.maxLoss)
        }

        let rawRatio = (lossAtPost - config.maxLoss) / (config.N * gainPerShare)
        if rawRatio > 1 + 1e-9 {
            return TrimSuggestion(
                kind: .unreachable,
                lossAtPost: lossAtPost,
                maxLoss: config.maxLoss,
                lossAtAll: Swift.max(0, config.N * config.P - config.N * model.exitUnit)
            )
        }

        let ratio = Swift.min(1, Swift.max(0, rawRatio))
        var requiredShares = ratio * config.N
        if config.lot {
            requiredShares = Swift.min(config.N, (requiredShares / 100 - 1e-9).rounded(.up) * 100)
        }
        return TrimSuggestion(
            kind: .suggest,
            lossAtPost: lossAtPost,
            maxLoss: config.maxLoss,
            requiredPct: config.N > 0
                ? Swift.min(100, (requiredShares / config.N * 100 - 1e-9).rounded(.up))
                : 0,
            requiredShares: requiredShares
        )
    }

    static func breakEven(_ config: PreEarningsConfig, _ model: PreEarningsModel) -> BreakEven {
        guard model.sold > 0 else { return BreakEven(be1: nil, be2: nil, bePc: nil) }
        let be1 = model.exitUnit
        let be2: Double?
        if config.coverPx > 0 {
            let left = model.sold - model.buyQty
            be2 = left > 0 ? (model.proceeds - model.buyCost) / left : nil
        } else {
            be2 = model.proceeds / (model.sold + model.buyQty * config.fee)
        }
        return BreakEven(be1: be1, be2: be2, bePc: be1 / (1 + config.fee))
    }

    static func exitComparison(_ config: PreEarningsConfig, _ model: PreEarningsModel) -> ExitComparison {
        let holdUnit = model.post
        let holdValue = model.sold * holdUnit
        return ExitComparison(
            holdUnit: holdUnit,
            exitUnit: model.exitUnit,
            holdValue: holdValue,
            exitValue: model.proceeds,
            holdPL: model.sold * (holdUnit - config.C),
            exitPL: model.sold * (model.exitUnit - config.C),
            holdPct: config.C > 0 ? (holdUnit / config.C - 1) * 100 : 0,
            exitPct: config.C > 0 ? (model.exitUnit / config.C - 1) * 100 : 0
        )
    }
}

// MARK: - Saved plans, holdings and journal

struct PreEarningsPlan: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var mode: TrimMode
    var sellPct: Double
    var targetWeightPct: Double
    var coverPct: Double
}

struct PreEarningsHolding: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var ticker: String
    var shares: Double
    var cost: Double
    var price: Double
    var sellPct: Double
    var coverPct: Double
    var movePct: Double?
}

struct PreEarningsJournalEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var date: String
    var ticker: String
    var note: String
    var shares: Double
    var cost: Double
    var sold: Double
    var sellPrice: Double
    var coverQty: Double
    var coverPrice: Double
    var postPrice: Double
    var movePct: Double
    var trimDelta: Double
    var coverDelta: Double
    var expectedDelta: Double?
}

/// Same shape as the web tool's JSON backup (`v: 3`), so files can be moved
/// between the web and iOS apps.
struct PreEarningsBackup: Codable, Sendable {
    var v: Int = 3
    var inputs: PreEarningsInputs?
    var plans: [PreEarningsPlan]?
    var portfolio: [PreEarningsHolding]?
    var portfolioMove: Double?
    var journal: [PreEarningsJournalEntry]?

    enum CodingKeys: String, CodingKey {
        case v, inputs, plans, portfolio, portfolioMove, journal
    }
}

struct PreEarningsPortfolioResult: Identifiable, Sendable {
    var holding: PreEarningsHolding
    var move: Double
    var sold: Double
    var outcome: EvalSold

    var id: String { holding.id }
}

struct PreEarningsPortfolioTotals: Equatable, Sendable {
    var value = 0.0
    var dHold = 0.0
    var dNo = 0.0
    var dCov = 0.0
    var vsNo = 0.0
    var vsCov = 0.0
}

struct PreEarningsPortfolioShock: Identifiable, Sendable {
    var move: Double
    var dHold: Double
    var dNo: Double
    var dCov: Double
    var vsNo: Double
    var vsCov: Double

    var id: Double { move }
}

struct PreEarningsPortfolioSummary: Sendable {
    var rows: [PreEarningsPortfolioResult]
    var totals: PreEarningsPortfolioTotals
    var shocks: [PreEarningsPortfolioShock]
}

enum PreEarningsPortfolio {
    /// Port of the web tool's multi-holding section.
    static func build(
        config: PreEarningsConfig,
        holdings: [PreEarningsHolding],
        commonMove: Double
    ) -> PreEarningsPortfolioSummary {
        func calculate(_ holding: PreEarningsHolding, forcedMove: Double? = nil) -> PreEarningsPortfolioResult {
            var holdingConfig = config
            holdingConfig.N = Swift.max(0, holding.shares)
            holdingConfig.C = Swift.max(0, holding.cost)
            holdingConfig.P = Swift.max(0, holding.price)
            holdingConfig.NAV = 0
            holdingConfig.s = Swift.min(100, Swift.max(0, holding.sellPct)) / 100
            holdingConfig.mode = .pct
            holdingConfig.cov = Swift.min(100, Swift.max(0, holding.coverPct)) / 100
            holdingConfig.sellPx = 0

            let sold = PreEarnings.soldQty(holdingConfig, holdingConfig.s)
            let move = forcedMove ?? (holding.movePct ?? commonMove) / 100
            let price = holdingConfig.P * (1 + Swift.max(-99, move))
            return PreEarningsPortfolioResult(
                holding: holding,
                move: move,
                sold: sold,
                outcome: PreEarnings.evalSold(holdingConfig, sold: sold, covRatio: holdingConfig.cov, price: price)
            )
        }

        let rows = holdings.map { calculate($0) }
        let totals = rows.reduce(PreEarningsPortfolioTotals()) { sum, row in
            PreEarningsPortfolioTotals(
                value: sum.value + row.holding.shares * row.holding.price,
                dHold: sum.dHold + row.outcome.dHold,
                dNo: sum.dNo + row.outcome.dNo,
                dCov: sum.dCov + row.outcome.dCov,
                vsNo: sum.vsNo + row.outcome.vsNo,
                vsCov: sum.vsCov + row.outcome.vsCov
            )
        }
        let shocks = [-15.0, -10, -7, -5, 0, 5, 7, 10].map { move in
            let results = holdings.map { calculate($0, forcedMove: move / 100).outcome }
            return PreEarningsPortfolioShock(
                move: move,
                dHold: results.reduce(0) { $0 + $1.dHold },
                dNo: results.reduce(0) { $0 + $1.dNo },
                dCov: results.reduce(0) { $0 + $1.dCov },
                vsNo: results.reduce(0) { $0 + $1.vsNo },
                vsCov: results.reduce(0) { $0 + $1.vsCov }
            )
        }
        return PreEarningsPortfolioSummary(rows: rows, totals: totals, shocks: shocks)
    }
}
