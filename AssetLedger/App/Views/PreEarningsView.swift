import SwiftUI
import Charts
import UniformTypeIdentifiers

struct PreEarningsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var tools: PreEarningsStore
    @Environment(\.colorScheme) private var scheme

    @State private var heatMetric: HeatMetric = .cover
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var exportDocument = ToolsFileDocument(data: Data())
    @State private var exportContentType: UTType = .json
    @State private var exportFilename = "pre-earnings.json"

    private enum Metric {
        case dHold
        case dNo
        case dCov
        case vsNo
        case vsCov

        func value(_ outcome: EvalSold) -> Double {
            switch self {
            case .dHold: return outcome.dHold
            case .dNo: return outcome.dNo
            case .dCov: return outcome.dCov
            case .vsNo: return outcome.vsNo
            case .vsCov: return outcome.vsCov
            }
        }
    }

    private var config: PreEarningsConfig { PreEarnings.toConfig(tools.inputs) }
    private var model: PreEarningsModel { PreEarnings.buildModel(config) }
    private var scenarioSet: ScenarioSet { PreEarnings.buildScenarioSet(config) }
    private var sensitivity: [SensitivityRow] { PreEarnings.buildSensitivity(config, model) }
    private var be: BreakEven { PreEarnings.breakEven(config, model) }
    private var suggestion: TrimSuggestion { PreEarnings.suggestTrim(config, model) }
    private var locks: LockTables { PreEarnings.buildLockTables(config, model) }
    private var comparison: ExitComparison { PreEarnings.exitComparison(config, model) }
    private var mv: MvResult? { PreEarnings.mvScan(config, scenarioSet) }
    private var heat: Heatmap { PreEarnings.buildHeatmap(config, scenarioSet, heatMetric) }
    private var outcomes: [EvalSold] {
        scenarioSet.rows.map { PreEarnings.evalSold(config, sold: model.sold, covRatio: config.cov, price: $0.price) }
    }

    private var weightSum: Double {
        scenarioSet.rows.reduce(0) { $0 + $1.weight }
    }

    private func ev(_ metric: Metric) -> Double {
        zip(scenarioSet.rows, outcomes).reduce(0) { $0 + (weightSum > 0 ? $1.0.weight : 0) * metric.value($1.1) }
    }

    private func sd(_ metric: Metric) -> Double {
        let average = ev(metric)
        return sqrt(zip(scenarioSet.rows, outcomes).reduce(0) {
            $0 + (weightSum > 0 ? $1.0.weight : 0) * pow(metric.value($1.1) - average, 2)
        })
    }

    private func worst(_ metric: Metric) -> Double {
        let active = zip(scenarioSet.rows, outcomes).filter { $0.0.probability > 0 }.map { metric.value($0.1) }
        return (active.isEmpty ? outcomes.map { metric.value($0) } : active).min() ?? 0
    }

    private var evNo: Double { ev(.vsNo) }
    private var evCov: Double { ev(.vsCov) }
    private var evMove: Double {
        scenarioSet.rows.reduce(0) { $0 + (weightSum > 0 ? $1.weight : 0) * $1.move * 100 }
    }
    private var evPrice: Double {
        scenarioSet.rows.reduce(0) { $0 + (weightSum > 0 ? $1.weight : 0) * $1.price }
    }
    private var badProbability: Double { (scenarioSet.rows.count > 2 ? scenarioSet.rows[2].weight : 0) * 100 }

    private var currentWeight: Double? {
        config.NAV > 0 && config.NAV >= config.N * config.P ? config.N * config.P / config.NAV * 100 : nil
    }
    private var otherAssets: Double { config.NAV - config.N * config.P }
    private var navAfterTrim: Double {
        config.NAV > 0 ? config.NAV - model.sold * (config.P - model.exitUnit) : 0
    }
    private var trimWeight: Double? {
        guard currentWeight != nil, navAfterTrim > 0 else { return nil }
        return model.remain * config.P / navAfterTrim * 100
    }
    private var holdPostWeight: Double? {
        guard currentWeight != nil, otherAssets + config.N * model.post > 0 else { return nil }
        return config.N * model.post / (otherAssets + config.N * model.post) * 100
    }
    private var finalWeight: Double? {
        guard currentWeight != nil, otherAssets + model.finalQty * model.post + model.cash > 0 else { return nil }
        return model.finalQty * model.post / (otherAssets + model.finalQty * model.post + model.cash) * 100
    }

    private var heatSelectedRow: Int {
        heat.rows.enumerated().reduce(0) { best, item in
            abs(item.element.sellPct - model.sEff * 100) < abs(heat.rows[best].sellPct - model.sEff * 100) ? item.offset : best
        }
    }
    private var heatSelectedCol: Int {
        heat.cols.enumerated().reduce(0) { best, item in
            abs(item.element - model.mEff * 100) < abs(heat.cols[best] - model.mEff * 100) ? item.offset : best
        }
    }

    private var exitPL: Double { model.sold * (model.exitUnit - config.C) }
    private var roundTrip: Double { model.buyQty * (model.exitUnit - model.Pc * (1 + config.fee)) }
    private var newAverage: Double {
        model.finalQty > 0
            ? (model.remain * config.C + model.buyQty * model.Pc * (1 + config.fee)) / model.finalQty
            : 0
    }
    private var avoided: Double { model.sold * (model.Ps - model.post) }
    private var sellCost: Double { -model.sold * model.Ps * (config.fee + config.tax) }
    private var buyFee: Double { -model.buyQty * model.Pc * config.fee }
    private var coverGap: Double { -model.buyQty * (model.Pc - model.post) }
    private var reconTotal: Double { avoided + sellCost + buyFee + coverGap }
    private var future: Double { model.post * (1 + config.aft) }
    private var holdFuture: Double { config.N * future }
    private var strategyFuture: Double { model.finalQty * future + model.cash }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                positionCard
                trimPlanCard
                outcomeInputsCard
                costsCard
                resultsCard
                breakEvenCard
                suggestionCard
                sensitivityCard
                scenariosCard
                heatmapCard
                locksCard
                comparisonCard
                PreEarningsExtrasView(config: config, model: model, scenarioSet: scenarioSet)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .keyboardDoneToolbar(store.t("Done"))
        .navigationTitle(store.t("Pre-earnings simulator"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        tools.resetInputs()
                    } label: {
                        Label(store.t("Reset defaults"), systemImage: "arrow.counterclockwise")
                    }
                    Button {
                        exportCSV()
                    } label: {
                        Label(store.t("Export CSV"), systemImage: "square.and.arrow.up")
                    }
                    Divider()
                    Button {
                        exportBackup()
                    } label: {
                        Label(store.t("Back up JSON"), systemImage: "externaldrive.badge.timemachine")
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label(store.t("Restore JSON"), systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onChange(of: tools.inputs) { _, _ in tools.save() }
        .onChange(of: tools.plans) { _, _ in tools.save() }
        .onChange(of: tools.holdings) { _, _ in tools.save() }
        .onChange(of: tools.journal) { _, _ in tools.save() }
        .onChange(of: tools.commonMove) { _, _ in tools.save() }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFilename
        ) { result in
            if case .failure = result {
                store.showToast(store.t("Export failed."), error: true)
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                do {
                    try tools.restore(from: url)
                    store.showToast(store.t("Backup restored successfully."))
                } catch {
                    store.showToast(store.t("Restore failed: the file is invalid or incompatible."), error: true)
                }
            case .failure:
                store.showToast(store.t("Restore failed: the file is invalid or incompatible."), error: true)
            }
        }
    }

    // MARK: - Inputs

    private var positionCard: some View {
        ToolCard(title: store.t("1. Current position")) {
            VStack(spacing: 12) {
                ToolNumberField(
                    label: store.t("Shares held"),
                    value: $tools.inputs.shares,
                    suffix: store.t("shares")
                )
                ToolNumberField(
                    label: store.t("Average cost"),
                    value: $tools.inputs.cost,
                    suffix: "đ"
                )
                ToolNumberField(
                    label: store.t("Total portfolio value"),
                    value: $tools.inputs.nav,
                    hint: store.t("Includes this stock and cash. Needed for target-weight mode."),
                    suffix: "đ"
                )
            }
        }
    }

    private var trimPlanCard: some View {
        ToolCard(title: store.t("2. Trim plan")) {
            VStack(alignment: .leading, spacing: 12) {
                Picker(store.t("How to size the trim"), selection: $tools.inputs.mode) {
                    Text(store.t("Sell %")).tag(TrimMode.pct)
                    Text(store.t("Target weight")).tag(TrimMode.weight)
                }
                .pickerStyle(.segmented)

                ToolNumberField(
                    label: store.t("Expected trim price"),
                    value: $tools.inputs.price,
                    hint: store.t("Used as the expected trim price and the baseline for post-earnings moves."),
                    suffix: "đ"
                )

                if tools.inputs.mode == .weight {
                    ToolNumberField(
                        label: store.t("Target weight after trim"),
                        value: $tools.inputs.targetWeightPct,
                        suffix: "%",
                        fractionDigits: 0...2
                    )
                }

                ToolSliderRow(
                    label: store.t("Sell before earnings"),
                    value: $tools.inputs.sellPct,
                    range: 0...100,
                    display: ToolFormat.percent(tools.inputs.sellPct, store.language, digits: 0)
                )
                .disabled(tools.inputs.mode == .weight)
                .opacity(tools.inputs.mode == .weight ? 0.45 : 1)

                ToolNote(
                    text: "\(store.t("Sell")) \(ToolFormat.shares(model.sold, store.language)) \(store.t("shares")) (\(ToolFormat.percent(model.sEff * 100, store.language, digits: 0))), \(store.t("buy back")) \(ToolFormat.shares(model.buyQty, store.language)) \(store.t("shares"))."
                        + (model.wNote == .weightUnavailable
                            ? " \(store.t("Portfolio value is missing or too small, so the sell percentage is used."))"
                            : "")
                )

                Toggle(store.t("Round down to 100-share lots"), isOn: $tools.inputs.lot)
                    .font(.subheadline)

                ToolSliderRow(
                    label: store.t("Cover ratio (buy back)"),
                    value: $tools.inputs.coverPct,
                    range: 0...100,
                    display: ToolFormat.percent(tools.inputs.coverPct, store.language, digits: 0)
                )
            }
        }
    }

    private var outcomeInputsCard: some View {
        ToolCard(title: store.t("3. Post-earnings outcome")) {
            VStack(alignment: .leading, spacing: 12) {
                ToolSliderRow(
                    label: store.t("Post-earnings price move"),
                    value: $tools.inputs.movePct,
                    range: -40...40,
                    display: ToolFormat.signedPercent(tools.inputs.movePct, store.language, digits: 0)
                )
                .onChange(of: tools.inputs.movePct) { _, _ in
                    if tools.inputs.postPrice > 0 { tools.inputs.postPrice = 0 }
                }

                ToolNumberField(
                    label: store.t("Actual post-earnings price"),
                    value: $tools.inputs.postPrice,
                    hint: store.t("Leave empty to simulate."),
                    suffix: "đ"
                )

                ToolSliderRow(
                    label: store.t("Move after covering"),
                    value: $tools.inputs.afterPct,
                    range: -30...30,
                    display: ToolFormat.signedPercent(tools.inputs.afterPct, store.language, digits: 0)
                )

                HStack(spacing: 8) {
                    ToolNumberField(label: store.t("Actual sell price"), value: $tools.inputs.sellPrice, suffix: "đ")
                    ToolNumberField(label: store.t("Actual cover price"), value: $tools.inputs.coverPrice, suffix: "đ")
                }

                ToolNote(text: store.t("Empty sell price uses the current price; empty cover price uses the post-earnings price."))
            }
        }
    }

    private var costsCard: some View {
        ToolCard(title: store.t("4. Costs and market conditions")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ToolNumberField(label: store.t("Fee per side"), value: $tools.inputs.feePct, suffix: "%", fractionDigits: 0...2)
                    ToolNumberField(label: store.t("Sell tax"), value: $tools.inputs.taxPct, suffix: "%", fractionDigits: 0...2)
                }
                HStack(spacing: 8) {
                    ToolNumberField(label: store.t("Daily price band"), value: $tools.inputs.bandPct, suffix: "%", fractionDigits: 0...1)
                    ToolNumberField(label: store.t("T+ settlement days"), value: $tools.inputs.tPlus, suffix: store.t("days"), fractionDigits: 0...0)
                }
                ToolNumberField(label: store.t("Fill rate when limit-locked"), value: $tools.inputs.fillPct, suffix: "%", fractionDigits: 0...0)
                ToolNote(text: store.t("Reference bands: HOSE 7%, HNX 10%, UPCoM 15%. Replace fees and tax with your broker’s actual rates."))
            }
        }
    }

    // MARK: - Results

    private var resultsCard: some View {
        ToolCard(
            title: store.t("Post-earnings result"),
            subtitle: store.t("Compare holding, trimming, and trimming plus covering.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ToolTileView(
                        label: store.t("Post-earnings price"),
                        value: money(model.post),
                        sub: "\(ToolFormat.signedPercent(model.mEff * 100, store.language)) \(store.t("vs current price"))",
                        tone: model.mEff > 0 ? AppTheme.up : model.mEff < 0 ? AppTheme.down : nil
                    )
                    ToolTileView(
                        label: store.t("Sold"),
                        value: "\(ToolFormat.shares(model.sold, store.language)) \(store.t("shares"))",
                        sub: "\(store.t("Sell price")) \(money(model.Ps)) · \(store.t("net proceeds")) \(money(model.proceeds))"
                    )
                    ToolTileView(
                        label: store.t("Covered"),
                        value: "\(ToolFormat.shares(model.buyQty, store.language)) \(store.t("shares"))",
                        sub: "\(store.t("Price")) \(money(model.Pc)) · \(store.t("cost")) \(money(model.buyCost))"
                    )
                    ToolTileView(
                        label: store.t("Cash left"),
                        value: money(model.cash),
                        sub: "\(store.t("Shares after cover")): \(ToolFormat.shares(model.finalQty, store.language))",
                        tone: model.cash > 0 ? AppTheme.up : model.cash < 0 ? AppTheme.down : nil
                    )
                    ToolTileView(
                        label: store.t("Realised P/L"),
                        value: ToolFormat.signedMoney(exitPL, store.language),
                        sub: "\(ToolFormat.percent(config.C > 0 ? (model.exitUnit / config.C - 1) * 100 : 0, store.language)) \(store.t("on cost"))",
                        tone: exitPL > 0 ? AppTheme.up : exitPL < 0 ? AppTheme.down : nil
                    )
                    ToolTileView(
                        label: store.t("Round trip"),
                        value: ToolFormat.signedMoney(roundTrip, store.language),
                        sub: "\(store.t("Net sell")) \(money(model.exitUnit)) · \(store.t("net buy")) \(money(model.Pc * (1 + config.fee)))",
                        tone: roundTrip > 0 ? AppTheme.up : roundTrip < 0 ? AppTheme.down : nil
                    )
                    ToolTileView(
                        label: store.t("Average cost after cover"),
                        value: money(newAverage),
                        sub: "\(store.t("Before trim")): \(money(config.C))"
                    )
                }

                if let currentWeight {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ToolChips(items: [
                                (store.t("Current weight"), ToolFormat.percent(currentWeight, store.language, digits: 0)),
                                (store.t("After trim"), trimWeight.map { ToolFormat.percent($0, store.language, digits: 0) } ?? "—"),
                                (
                                    store.t("After earnings + cover"),
                                    (finalWeight.map { ToolFormat.percent($0, store.language, digits: 0) } ?? "—")
                                        + (holdPostWeight.map { " (\(store.t("hold")) \(ToolFormat.percent($0, store.language, digits: 0)))" } ?? "")
                                ),
                            ])
                        }
                    }
                } else {
                    ToolNote(text: store.t("Enter total portfolio value to see weights."))
                }
            }
        }
    }

    private var breakEvenCard: some View {
        ToolCard(
            title: store.t("Break-even"),
            subtitle: store.t("The post-earnings price where trimming equals holding.")
        ) {
            if be.be1 == nil {
                ToolNote(text: store.t("No shares sold yet, so there is no break-even. Increase the trim ratio in section 2."))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ToolTileView(
                            label: store.t("Break-even: trim only"),
                            value: money(be.be1 ?? 0),
                            sub: "\(ToolFormat.signedPercent(((be.be1 ?? 0) / max(config.P, 1) - 1) * 100, store.language, digits: 2)) \(store.t("vs current price"))"
                        )
                        ToolTileView(
                            label: store.t("Break-even: trim + cover"),
                            value: be.be2.map { money($0) } ?? "—",
                            sub: be.be2.map { "\(ToolFormat.signedPercent(($0 / max(config.P, 1) - 1) * 100, store.language, digits: 2)) \(store.t("vs current price"))" } ?? store.t("Not defined")
                        )
                        ToolTileView(
                            label: store.t("Break-even buy-back price"),
                            value: be.bePc.map { money($0) } ?? "—",
                            sub: store.t("Buying below this makes the round trip profitable.")
                        )
                    }
                    if let be1 = be.be1 {
                        ToolNote(text: "\(store.t("At the selected post-earnings price")) \(money(model.post)), " + (model.post < be1
                            ? store.t("trimming is better than holding.")
                            : model.post > be1
                                ? store.t("holding is better than trimming.")
                                : store.t("the two options are equal.")))
                    }
                }
            }
        }
    }

    private var suggestionCard: some View {
        ToolCard(
            title: store.t("Trim suggestion for your max loss"),
            subtitle: store.t("Minimum trim so the loss at the selected price stays within your limit.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ToolNumberField(
                    label: store.t("Maximum acceptable loss"),
                    value: $tools.inputs.maxLoss,
                    hint: store.t("0 disables the suggestion."),
                    suffix: "đ"
                )

                switch suggestion.kind {
                case .suggest:
                    ToolNote(text: "\(store.t("Trim at least")) \(ToolFormat.percent(suggestion.requiredPct ?? 0, store.language, digits: 0)) (~\(ToolFormat.shares(suggestion.requiredShares ?? 0, store.language)) \(store.t("shares"))). \(store.t("Holding would lose about")) \(money(suggestion.lossAtPost)).")
                    Button {
                        tools.inputs.mode = .pct
                        tools.inputs.sellPct = suggestion.requiredPct ?? tools.inputs.sellPct
                    } label: {
                        Text(store.t("Apply") + " \(Int((suggestion.requiredPct ?? 0).rounded()))%")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(AppTheme.accentStrong(scheme))
                            .background(AppTheme.accentSoft(scheme), in: Capsule())
                    }
                    .buttonStyle(.plain)
                case .disabled:
                    ToolNote(text: store.t("Enter a maximum loss to calculate the minimum trim."))
                case .noDrop:
                    ToolNote(text: store.t("Move the price change below zero or enter an actual price below the current price to calculate a trim."))
                case .withinLimit:
                    ToolNote(text: "\(store.t("If you hold, the loss is about")) \(money(suggestion.lossAtPost)), \(store.t("still inside the limit.")) \(money(suggestion.maxLoss)).")
                case .costTooHigh:
                    ToolNote(text: store.t("The selected drop is smaller than the selling cost; trimming does not reduce the loss."))
                case .unreachable:
                    ToolNote(text: "\(store.t("The limit is below what is achievable: selling everything still loses about")) \(money(suggestion.lossAtAll ?? 0)).")
                }
            }
        }
    }

    // MARK: - Sensitivity

    private var sensitivityCard: some View {
        ToolCard(
            title: store.t("Sensitivity to post-earnings price"),
            subtitle: store.t("Change in wealth versus today.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                PreEarningsChartView(config: config, model: model, breakEvenPrice: be.be1, language: store.language)

                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Move"))
                            ToolHeaderCell(text: store.t("Post price"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Trim"))
                            ToolHeaderCell(text: store.t("Trim - hold"))
                            ToolHeaderCell(text: store.t("Cover - hold"))
                        }
                        ForEach(sensitivity) { row in
                            GridRow {
                                ToolBodyCell(
                                    text: (row.selected ? "• " : "") + ToolFormat.signedPercent(row.movePct, store.language),
                                    strong: row.selected
                                )
                                ToolBodyCell(text: money(row.outcome.price))
                                deltaCell(row.outcome.dHold)
                                deltaCell(row.outcome.dNo)
                                deltaCell(row.outcome.vsNo)
                                deltaCell(row.outcome.vsCov)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Scenarios

    private var scenariosCard: some View {
        ToolCard(
            title: store.t("Scenarios and expected value"),
            subtitle: store.t("Enter probabilities for three scenarios; the tool normalises them to 100%.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Color.clear.frame(width: 74, height: 1)
                    ToolHeaderCell(text: store.t("Move"))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    ToolHeaderCell(text: store.t("Probability"))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                ForEach(tools.inputs.scenarios.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Text(scenarioName(index))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.ink(scheme))
                            .frame(width: 74, alignment: .leading)
                        ToolInlineNumberField(
                            placeholder: store.t("Move"),
                            value: $tools.inputs.scenarios[index].movePct,
                            suffix: "%"
                        )
                        ToolInlineNumberField(
                            placeholder: store.t("Probability"),
                            value: $tools.inputs.scenarios[index].probability,
                            suffix: "%"
                        )
                    }
                }

                if abs(scenarioSet.total - 100) > 0.01 {
                    ToolNote(
                        text: "\(store.t("Total probability is")) \(ToolFormat.percent(scenarioSet.total, store.language, digits: 1)), \(store.t("the tool normalises it automatically."))",
                        tone: AppTheme.down
                    )
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ToolTileView(
                        label: store.t("EV: trim - hold"),
                        value: ToolFormat.signedMoney(evNo, store.language),
                        sub: ToolFormat.signedPercent(evNo / max(config.N * config.P, 1) * 100, store.language, digits: 2),
                        tone: evNo > 0 ? AppTheme.up : evNo < 0 ? AppTheme.down : nil
                    )
                    ToolTileView(
                        label: store.t("EV: cover - hold"),
                        value: ToolFormat.signedMoney(evCov, store.language),
                        sub: ToolFormat.signedPercent(evCov / max(config.N * config.P, 1) * 100, store.language, digits: 2),
                        tone: evCov > 0 ? AppTheme.up : evCov < 0 ? AppTheme.down : nil
                    )
                    ToolTileView(
                        label: store.t("Std dev: hold"),
                        value: money(sd(.dHold)),
                        sub: store.t("Dispersion across scenarios")
                    )
                    ToolTileView(
                        label: store.t("Std dev: trim"),
                        value: money(sd(.dNo)),
                        sub: sd(.dHold) > 0
                            ? "\(ToolFormat.percent((1 - sd(.dNo) / sd(.dHold)) * 100, store.language, digits: 0)) \(store.t("lower than holding"))"
                            : nil
                    )
                }

                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Scenario"))
                            ToolHeaderCell(text: store.t("Move"))
                            ToolHeaderCell(text: store.t("Probability"))
                            ToolHeaderCell(text: store.t("Price"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Trim"))
                            ToolHeaderCell(text: store.t("Cover"))
                            ToolHeaderCell(text: store.t("Trim - hold"))
                            ToolHeaderCell(text: store.t("Cover - hold"))
                        }
                        ForEach(Array(scenarioSet.rows.enumerated()), id: \.offset) { index, row in
                            GridRow {
                                ToolBodyCell(text: scenarioName(index))
                                ToolBodyCell(text: ToolFormat.signedPercent(row.move * 100, store.language))
                                ToolBodyCell(text: ToolFormat.percent(row.probability, store.language))
                                ToolBodyCell(text: money(row.price))
                                deltaCell(outcomes[index].dHold)
                                deltaCell(outcomes[index].dNo)
                                deltaCell(outcomes[index].dCov)
                                deltaCell(outcomes[index].vsNo)
                                deltaCell(outcomes[index].vsCov)
                            }
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Expected value"), strong: true)
                            ToolBodyCell(text: ToolFormat.signedPercent(evMove, store.language, digits: 2), strong: true)
                            ToolBodyCell(text: "100%", strong: true)
                            ToolBodyCell(text: money(evPrice), strong: true)
                            deltaCell(ev(.dHold))
                            deltaCell(ev(.dNo))
                            deltaCell(ev(.dCov))
                            deltaCell(evNo)
                            deltaCell(evCov)
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Std deviation"))
                            ToolBodyCell(text: "")
                            ToolBodyCell(text: "")
                            ToolBodyCell(text: "")
                            ToolBodyCell(text: money(sd(.dHold)))
                            ToolBodyCell(text: money(sd(.dNo)))
                            ToolBodyCell(text: money(sd(.dCov)))
                            ToolBodyCell(text: "")
                            ToolBodyCell(text: "")
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Worst scenario"))
                            ToolBodyCell(text: "")
                            ToolBodyCell(text: "")
                            ToolBodyCell(text: "")
                            deltaCell(worst(.dHold))
                            deltaCell(worst(.dNo))
                            deltaCell(worst(.dCov))
                            deltaCell(worst(.vsNo))
                            deltaCell(worst(.vsCov))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(pStarText(PreEarnings.pStar(outcomes, scenarioSet, .vsNo), label: store.t("Trim only")))
                    Text(pStarText(PreEarnings.pStar(outcomes, scenarioSet, .vsCov), label: store.t("Trim + cover")))
                }
                .font(.caption)
                .foregroundStyle(AppTheme.muted(scheme))
                .fixedSize(horizontal: false, vertical: true)

                if let mv {
                    VStack(alignment: .leading, spacing: 6) {
                        ToolNote(text: "\(store.t("Mean-variance suggestion (risk aversion =")) \(Money.number(tools.inputs.lambda, store.language, fractionDigits: 2))): \(mv.pct)% \(store.t("of the position")) (~\(ToolFormat.shares(mv.sold, store.language)) \(store.t("shares"))). \(store.t("This balances your inputs; it is not a recommendation."))")
                        Button {
                            tools.inputs.mode = .pct
                            tools.inputs.sellPct = Double(mv.pct)
                        } label: {
                            Text(store.t("Apply") + " \(mv.pct)%")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .foregroundStyle(AppTheme.accentStrong(scheme))
                                .background(AppTheme.accentSoft(scheme), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Heatmap

    private var heatmapCard: some View {
        ToolCard(
            title: store.t("Heatmap"),
            subtitle: store.t("Trim versus hold across sell ratio and post-earnings price.")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $heatMetric) {
                    ForEach(HeatMetric.allCases) { metric in
                        Text(heatMetricLabel(metric)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)

                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 4, verticalSpacing: 4) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Sell ↓ / Price →"))
                                .frame(width: 88, alignment: .leading)
                            ForEach(heat.cols, id: \.self) { col in
                                ToolHeaderCell(text: ToolFormat.signedPercent(col, store.language, digits: 0))
                                    .frame(width: 64, alignment: .trailing)
                            }
                            ToolHeaderCell(text: "EV")
                                .frame(width: 64, alignment: .trailing)
                        }
                        ForEach(Array(heat.rows.enumerated()), id: \.offset) { rowIndex, row in
                            GridRow {
                                ToolBodyCell(
                                    text: "\(Int(row.sellPct))% (\(ToolFormat.shares(row.sold, store.language)))",
                                    strong: rowIndex == heatSelectedRow
                                )
                                .frame(width: 88, alignment: .leading)
                                ForEach(Array(row.values.enumerated()), id: \.offset) { colIndex, value in
                                    heatCell(
                                        value,
                                        selected: rowIndex == heatSelectedRow && colIndex == heatSelectedCol
                                    )
                                }
                                heatCell(row.ev, selected: false)
                            }
                        }
                    }
                }

                ToolNote(text: store.t("Green: trimming beats holding. Red: worse. The outlined cell is nearest the current plan."))
            }
        }
    }

    // MARK: - Limit locks

    private var locksCard: some View {
        ToolCard(
            title: store.t("Limit locks and T+"),
            subtitle: store.t("What happens when you cannot exit or buy back because the price is locked.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ToolTileView(
                        label: store.t("Daily band"),
                        value: "±\(ToolFormat.percent(config.band * 100, store.language))",
                        sub: "\(money(config.P * (1 - config.band))) – \(money(config.P * (1 + config.band)))"
                    )
                    ToolTileView(
                        label: store.t("Fill rate when locked"),
                        value: ToolFormat.percent(config.fill * 100, store.language, digits: 0),
                        sub: store.t("Assumed share of orders filled")
                    )
                    ToolTileView(
                        label: store.t("Cover locked by T+"),
                        value: "\(ToolFormat.shares(model.buyQty, store.language)) \(store.t("shares"))",
                        sub: model.buyQty > 0
                            ? "\(money(model.buyQty * model.Pc)) \(store.t("for")) \(Int(config.tPlus)) \(store.t("sessions"))"
                            : store.t("No cover")
                    )
                    ToolTileView(
                        label: store.t("Max loss while locked"),
                        value: locks.lockLoss > 0 ? ToolFormat.signedMoney(-locks.lockLoss, store.language) : "—",
                        sub: locks.lockLoss > 0
                            ? "\(ToolFormat.percent(-locks.lockPct, store.language)) \(store.t("of the covered value"))"
                            : nil,
                        tone: locks.lockLoss > 0 ? AppTheme.down : nil
                    )
                }

                ToolSubhead(text: store.t("Consecutive floor locks"))
                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Sessions"))
                            ToolHeaderCell(text: store.t("Price"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Trim"))
                            ToolHeaderCell(text: store.t("Trim - hold"))
                            ToolHeaderCell(text: store.t("Stuck: hold"))
                            ToolHeaderCell(text: store.t("Stuck: trim"))
                        }
                        ForEach(locks.down) { row in
                            GridRow {
                                ToolBodyCell(text: "\(row.sessions)")
                                ToolBodyCell(text: money(row.price))
                                deltaCell(row.dHold)
                                deltaCell(row.dNo)
                                deltaCell(row.vs)
                                ToolBodyCell(text: money(row.stuckHold))
                                ToolBodyCell(text: money(row.stuckTrim))
                            }
                        }
                    }
                }

                ToolSubhead(text: store.t("Consecutive ceiling locks"))
                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Sessions"))
                            ToolHeaderCell(text: store.t("Price"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Trim"))
                            ToolHeaderCell(text: store.t("Cover"))
                            ToolHeaderCell(text: store.t("Cover - hold"))
                            ToolHeaderCell(text: store.t("Unfilled cover"))
                        }
                        ForEach(locks.up) { row in
                            GridRow {
                                ToolBodyCell(text: "\(row.sessions)")
                                ToolBodyCell(text: money(row.price))
                                deltaCell(row.dHold)
                                deltaCell(row.dNo)
                                deltaCell(row.dCov)
                                deltaCell(row.vs)
                                ToolBodyCell(text: "\(ToolFormat.shares(row.unfilled, store.language)) \(store.t("shares"))")
                            }
                        }
                    }
                }

                ToolNote(text: store.t("Covered shares cannot be sold until T+ settles. If the price reverses during that time, the cover cannot be cut."))
            }
        }
    }

    // MARK: - Comparison

    private var comparisonCard: some View {
        ToolCard(
            title: store.t("Compare the three options"),
            subtitle: store.t("At the selected post-earnings price.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Item"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Trim"))
                            ToolHeaderCell(text: store.t("Trim + cover"))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Shares"))
                            ToolBodyCell(text: ToolFormat.shares(config.N, store.language))
                            ToolBodyCell(text: ToolFormat.shares(model.remain, store.language))
                            ToolBodyCell(text: ToolFormat.shares(model.finalQty, store.language))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Stock value"))
                            ToolBodyCell(text: money(model.hold))
                            ToolBodyCell(text: money(model.remain * model.post))
                            ToolBodyCell(text: money(model.finalQty * model.post))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Cash from trades"))
                            ToolBodyCell(text: money(0))
                            ToolBodyCell(text: money(model.proceeds))
                            ToolBodyCell(text: money(model.cash))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Total wealth"))
                            ToolBodyCell(text: money(model.hold))
                            ToolBodyCell(text: money(model.no))
                            ToolBodyCell(text: money(model.cv))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("P/L versus cost"))
                            deltaCell(model.hold - config.N * config.C)
                            deltaCell(model.no - config.N * config.C)
                            deltaCell(model.cv - config.N * config.C)
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Difference vs hold"), strong: true)
                            ToolBodyCell(text: money(0), strong: true)
                            deltaCell(model.vsNo)
                            deltaCell(model.vsCov)
                        }
                    }
                }

                ToolSubhead(text: store.t("Sold shares: exit or hold?"))
                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Item"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Sell"))
                            ToolHeaderCell(text: store.t("Sell - hold"))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Price per share"))
                            ToolBodyCell(text: money(comparison.holdUnit))
                            ToolBodyCell(text: money(comparison.exitUnit))
                            deltaCell(comparison.exitUnit - comparison.holdUnit)
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Value of this slice"))
                            ToolBodyCell(text: money(comparison.holdValue))
                            ToolBodyCell(text: money(comparison.exitValue))
                            deltaCell(comparison.exitValue - comparison.holdValue)
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("P/L versus cost"))
                            deltaCell(comparison.holdPL)
                            deltaCell(comparison.exitPL)
                            deltaCell(comparison.exitPL - comparison.holdPL)
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Return on cost"))
                            ToolBodyCell(text: ToolFormat.signedPercent(comparison.holdPct, store.language, digits: 2))
                            ToolBodyCell(text: ToolFormat.signedPercent(comparison.exitPct, store.language, digits: 2))
                            ToolBodyCell(text: ToolFormat.signedPercent(comparison.exitPct - comparison.holdPct, store.language, digits: 2))
                        }
                    }
                }

                ToolSubhead(text: store.t("Reconcile the difference versus holding"))
                VStack(spacing: 6) {
                    ValueRow(label: store.t("Avoided loss / missed upside on sold shares"), value: ToolFormat.signedMoney(avoided, store.language))
                    ValueRow(label: store.t("Sell fees and tax"), value: ToolFormat.signedMoney(sellCost, store.language))
                    ValueRow(label: store.t("Buy-back fee"), value: ToolFormat.signedMoney(buyFee, store.language))
                    ValueRow(label: store.t("Cover price gap versus post price"), value: ToolFormat.signedMoney(coverGap, store.language))
                    Divider()
                    ValueRow(label: store.t("Total difference versus holding"), value: ToolFormat.signedMoney(reconTotal, store.language), strong: true)
                }

                ToolSubhead(text: store.t("After cover and the next move"))
                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Item"))
                            ToolHeaderCell(text: store.t("Hold"))
                            ToolHeaderCell(text: store.t("Strategy"))
                            ToolHeaderCell(text: store.t("Difference"))
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Valuation price"))
                            ToolBodyCell(text: money(future))
                            ToolBodyCell(text: money(future))
                            ToolBodyCell(text: "—")
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("Total wealth"))
                            ToolBodyCell(text: money(holdFuture))
                            ToolBodyCell(text: money(strategyFuture))
                            deltaCell(strategyFuture - holdFuture)
                        }
                        GridRow {
                            ToolBodyCell(text: store.t("P/L versus cost"))
                            deltaCell(holdFuture - config.N * config.C)
                            deltaCell(strategyFuture - config.N * config.C)
                            deltaCell(strategyFuture - holdFuture)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func money(_ value: Double) -> String {
        ToolFormat.money(value, store.language)
    }

    private func deltaCell(_ value: Double) -> some View {
        ToolDeltaText(value: value, language: store.language)
            .frame(width: 96, alignment: .trailing)
    }

    private func scenarioName(_ index: Int) -> String {
        switch index {
        case 0: return store.t("Bull")
        case 1: return store.t("Base")
        default: return store.t("Bear")
        }
    }

    private func heatMetricLabel(_ metric: HeatMetric) -> String {
        switch metric {
        case .cover: return store.t("With cover")
        case .trim: return store.t("No cover")
        case .pct: return store.t("% of position")
        }
    }

    private func heatValue(_ value: Double) -> String {
        heatMetric == .pct
            ? ToolFormat.signedPercent(value, store.language)
            : ToolFormat.money(value, store.language, compact: true)
    }

    private func heatColor(_ value: Double) -> Color? {
        guard heat.maxAbs > 0, abs(value) >= 1e-9 else { return nil }
        let alpha = 0.1 + 0.55 * min(1, abs(value) / heat.maxAbs)
        return value > 0 ? AppTheme.up.opacity(alpha) : AppTheme.down.opacity(alpha)
    }

    @ViewBuilder
    private func heatCell(_ value: Double?, selected: Bool) -> some View {
        if let value {
            Text(heatValue(value))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 64, height: 26)
                .background(heatColor(value) ?? AppTheme.surface2(scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? AppTheme.accentStrong(scheme) : .clear, lineWidth: 1.6)
                )
                .clipShape(RoundedRectangle(cornerRadius: 5))
        } else {
            Text("—")
                .font(.caption2)
                .foregroundStyle(AppTheme.muted(scheme))
                .frame(width: 64, height: 26)
        }
    }

    private func pStarText(_ result: PStarResult, label: String) -> String {
        switch result {
        case .zero:
            return "\(label): \(store.t("roughly equal in every scenario."))"
        case .always:
            return "\(label): \(store.t("better in every scenario entered."))"
        case .never:
            return "\(label): \(store.t("not better in any scenario entered."))"
        case .above(let threshold):
            return "\(label): \(store.t("better only if the bear probability is above")) \(ToolFormat.percent(threshold, store.language)) (\(store.t("currently")) \(ToolFormat.percent(badProbability, store.language)))."
        case .below(let threshold):
            return "\(label): \(store.t("better only if the bear probability is below")) \(ToolFormat.percent(threshold, store.language)) (\(store.t("currently")) \(ToolFormat.percent(badProbability, store.language)))."
        }
    }

    // MARK: - Export

    private func exportCSV() {
        let rows = buildCSVRows()
        let csv = "\u{FEFF}" + rows.map { row in row.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n")
        let stamp = csvStamp()
        exportDocument = ToolsFileDocument(data: Data(csv.utf8))
        exportContentType = .commaSeparatedText
        exportFilename = "pre-earnings-\(stamp).csv"
        showExporter = true
    }

    private func exportBackup() {
        do {
            exportDocument = ToolsFileDocument(data: try tools.backupData())
            exportContentType = .json
            exportFilename = "pre-earnings-backup-\(DateText.todayISO()).json"
            showExporter = true
        } catch {
            store.showToast(store.t("Export failed."), error: true)
        }
    }

    private func csvCell(_ value: Any?) -> String {
        guard let value else { return "" }
        if let number = value as? Double {
            return String(format: "%.2f", number).replacingOccurrences(of: ",", with: ".")
        }
        if let number = value as? Int {
            return "\(number)"
        }
        let text = String(describing: value).replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(text)\""
    }

    private func csvStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: Date())
    }

    private func buildCSVRows() -> [[Any?]] {
        var rows: [[Any?]] = []
        func add(_ cells: Any?...) { rows.append(cells) }
        add("THÔNG SỐ", "Giá trị")
        add("Số cổ phiếu", config.N)
        add("Giá vốn", config.C)
        add("Giá bán dự kiến khi hạ tỷ trọng", config.P)
        add("Tổng danh mục", config.NAV == 0 ? nil : config.NAV)
        add("Tỷ lệ bán thực tế (%)", model.sEff * 100)
        add("Tỷ lệ cover (%)", config.cov * 100)
        add("Giá sau BCTC", model.post)
        add("Giá bán thực tế", model.Ps)
        add("Giá cover thực tế", model.Pc)
        add("Giá sau cover và biến động tiếp theo", future)
        add(nil)
        add("KẾT QUẢ", "Giá trị")
        add("Cổ phiếu bán", model.sold)
        add("Cổ phiếu cover", model.buyQty)
        add("Tiền thu ròng", model.proceeds)
        add("Tiền mua cover", model.buyCost)
        add("Tiền mặt còn lại", model.cash)
        add("Tổng tài sản nếu giữ", model.hold)
        add("Tổng tài sản sau hạ", model.no)
        add("Tổng tài sản sau cover", model.cv)
        add("Hạ chưa cover - giữ", model.vsNo)
        add("Hạ + cover - giữ", model.vsCov)
        add(nil)
        add("ĐỘ NHẠY", "Biến động (%)", "Giá sau BCTC", "Giữ nguyên", "Hạ chưa cover", "Hạ - giữ", "Cover - giữ")
        for row in sensitivity {
            add(row.movePct, row.outcome.price, row.outcome.dHold, row.outcome.dNo, row.outcome.vsNo, row.outcome.vsCov)
        }
        add(nil)
        add("KỊCH BẢN", "Biến động (%)", "Xác suất (%)", "Giá", "Giữ nguyên", "Hạ chưa cover", "Hạ + cover")
        for (index, row) in scenarioSet.rows.enumerated() {
            add(row.move * 100, row.probability, row.price, outcomes[index].dHold, outcomes[index].dNo, outcomes[index].dCov)
        }
        return rows
    }
}

// MARK: - Chart

struct PreEarningsChartView: View {
    let config: PreEarningsConfig
    let model: PreEarningsModel
    let breakEvenPrice: Double?
    let language: AppLanguage
    @Environment(\.colorScheme) private var scheme

    private struct Point: Identifiable {
        let id: String
        let move: Double
        let value: Double
        let series: String
    }

    private var points: [Point] {
        let moves = (-20...20).map { Double($0) * 2 }
        var result: [Point] = []
        for move in moves {
            let outcome = PreEarnings.evalSold(config, sold: model.sold, covRatio: config.cov, price: config.P * (1 + move / 100))
            result.append(Point(id: "hold-\(move)", move: move, value: outcome.dHold, series: "Hold"))
            result.append(Point(id: "trim-\(move)", move: move, value: outcome.dNo, series: "Trim"))
            result.append(Point(id: "cover-\(move)", move: move, value: outcome.dCov, series: "Trim + cover"))
        }
        return result
    }

    private var breakEvenPercent: Double? {
        guard let breakEvenPrice, config.P > 0 else { return nil }
        let value = (breakEvenPrice / config.P - 1) * 100
        return value >= -40 && value <= 40 ? value : nil
    }

    private var selectedPercent: Double {
        min(40, max(-40, model.mEff * 100))
    }

    private var colorScale: KeyValuePairs<String, Color> {
        [
            "Hold": Color(hex: 0x3F6FD1),
            "Trim": Color(hex: 0x1F8A65),
            "Trim + cover": Color(hex: 0xA06A1F),
        ]
    }

    var body: some View {
        Chart {
            if let breakEvenPercent {
                RuleMark(x: .value("Break-even", breakEvenPercent))
                    .foregroundStyle(Color(hex: 0x8A5CC7))
                    .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [2, 3]))
            }
            RuleMark(x: .value("Selected", selectedPercent))
                .foregroundStyle(AppTheme.muted(scheme))
                .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
            ForEach(points) { point in
                LineMark(
                    x: .value("Move", point.move),
                    y: .value("Change", point.value),
                    series: .value("Series", point.series)
                )
                .foregroundStyle(by: .value("Series", point.series))
                .lineStyle(StrokeStyle(lineWidth: 2.2))
            }
        }
        .chartForegroundStyleScale(colorScale)
        .chartXScale(domain: -40...40)
        .chartXAxis {
            AxisMarks(values: [-40, -30, -20, -10, 0, 10, 20, 30, 40]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let move = value.as(Double.self) {
                        Text("\(move > 0 ? "+" : "")\(Int(move))%")
                            .font(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(ToolFormat.money(amount, language, compact: true))
                            .font(.caption2)
                    }
                }
            }
        }
        .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
        .frame(height: 260)
    }
}
