import SwiftUI
import UniformTypeIdentifiers

struct PreEarningsExtrasView: View {
    let config: PreEarningsConfig
    let model: PreEarningsModel
    let scenarioSet: ScenarioSet

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var tools: PreEarningsStore
    @Environment(\.colorScheme) private var scheme

    @State private var planName = ""
    @State private var ticker = ""
    @State private var journalDate = Date()
    @State private var journalNote = ""
    @State private var message = ""
    @State private var showExporter = false
    @State private var exportDocument = ToolsFileDocument(data: Data())

    var body: some View {
        VStack(spacing: 14) {
            if !message.isEmpty {
                ToolNote(text: message)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            plansCard
            portfolioCard
            journalCard
            guideCard
        }
    }

    // MARK: - Plans

    private struct PlanRow: Identifiable {
        let plan: PreEarningsPlan?
        let key: String
        let name: String
        let sold: Double
        let result: EvalSold
        let expected: Double?
        let worst: Double
        let selected: Bool

        var id: String { key }
    }

    private var planRows: [PlanRow] {
        let entries: [PreEarningsPlan?] = [nil] + tools.plans
        return entries.enumerated().map { index, plan in
            let sold: Double
            if let plan {
                if plan.mode == .weight {
                    var planConfig = config
                    planConfig.targetW = PreEarnings.clamp(plan.targetWeightPct / 100, 0, 1)
                    sold = PreEarnings.soldByWeight(planConfig)
                        ?? PreEarnings.soldQty(config, PreEarnings.clamp(plan.sellPct / 100, 0, 1))
                } else {
                    sold = PreEarnings.soldQty(config, PreEarnings.clamp(plan.sellPct / 100, 0, 1))
                }
            } else {
                sold = model.sold
            }
            let coverPct = plan.map { PreEarnings.clamp($0.coverPct / 100, 0, 1) } ?? PreEarnings.clamp(tools.inputs.coverPct / 100, 0, 1)
            let result = PreEarnings.evalSold(config, sold: sold, covRatio: coverPct, price: model.post)
            let scenarioResults = scenarioSet.rows.map {
                PreEarnings.evalSold(config, sold: sold, covRatio: coverPct, price: $0.price)
            }
            let expected = scenarioSet.total > 0
                ? zip(scenarioSet.rows, scenarioResults).reduce(0) { $0 + $1.0.weight * $1.1.vsNo }
                : nil
            let active = zip(scenarioSet.rows, scenarioResults)
                .filter { $0.0.probability > 0 }
                .map { $0.1.dNo }
            let worst = (active.isEmpty ? scenarioResults.map { $0.dNo } : active).min() ?? 0
            let name = plan?.name ?? store.t("Current plan")
            return PlanRow(
                plan: plan,
                key: plan?.id ?? "current",
                name: name,
                sold: sold,
                result: result,
                expected: expected,
                worst: worst,
                selected: index == 0
            )
        }
    }

    private var plansCard: some View {
        ToolCard(
            title: store.t("G. Compare saved plans"),
            subtitle: store.t("Save up to 6 plans and compare them using the same position, prices, and scenarios.")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField(store.t("Plan name"), text: $planName)
                        .font(.system(.body, design: .rounded))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.surface2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button {
                        savePlan()
                    } label: {
                        Text(store.t("Save current plan"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .foregroundStyle(AppTheme.accentStrong(scheme))
                            .background(AppTheme.accentSoft(scheme), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(tools.plans.count >= 6)
                    .opacity(tools.plans.count >= 6 ? 0.5 : 1)
                }
                ToolNote(text: "\(tools.plans.count)/6")

                ToolTableView {
                    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            ToolHeaderCell(text: store.t("Plan"))
                            ToolHeaderCell(text: store.t("Sell"))
                            ToolHeaderCell(text: store.t("Cover"))
                            ToolHeaderCell(text: store.t("Trim - hold (selected price)"))
                            ToolHeaderCell(text: store.t("Cover - hold"))
                            ToolHeaderCell(text: "EV")
                            ToolHeaderCell(text: store.t("Worst scenario"))
                            ToolHeaderCell(text: "")
                        }
                        ForEach(planRows) { row in
                            GridRow {
                                ToolBodyCell(text: row.name, strong: row.selected)
                                ToolBodyCell(text: ToolFormat.shares(row.sold, store.language))
                                ToolBodyCell(text: ToolFormat.shares(row.result.buyQty, store.language))
                                deltaCell(row.result.vsNo)
                                deltaCell(row.result.vsCov)
                                ToolBodyCell(text: row.expected.map { ToolFormat.signedMoney($0, store.language) } ?? "—")
                                deltaCell(row.worst)
                                HStack(spacing: 6) {
                                    if let plan = row.plan {
                                        Button {
                                            applyPlan(plan)
                                        } label: {
                                            Text(store.t("Apply"))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(AppTheme.accentStrong(scheme))
                                        }
                                        .buttonStyle(.plain)
                                        Button {
                                            tools.plans.removeAll { $0.id == plan.id }
                                        } label: {
                                            Text(store.t("Delete"))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(AppTheme.down)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .frame(width: 90, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
    }

    private func savePlan() {
        guard tools.plans.count < 6 else {
            message = store.t("Maximum of 6 plans reached. Delete one before saving.")
            return
        }
        let trimmed = planName.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultName = tools.inputs.mode == .weight
            ? "\(store.t("Target")) \(Money.number(tools.inputs.targetWeightPct, store.language, fractionDigits: 2))%"
            : "\(store.t("Sell")) \(Money.number(tools.inputs.sellPct, store.language, fractionDigits: 2))%"
        let plan = PreEarningsPlan(
            id: UUID().uuidString.lowercased(),
            name: trimmed.isEmpty ? "\(defaultName) · \(store.t("cover")) \(Money.number(tools.inputs.coverPct, store.language, fractionDigits: 2))%" : trimmed,
            mode: tools.inputs.mode,
            sellPct: tools.inputs.sellPct,
            targetWeightPct: tools.inputs.targetWeightPct,
            coverPct: tools.inputs.coverPct
        )
        tools.plans.append(plan)
        planName = ""
        message = store.t("Plan saved.")
    }

    private func applyPlan(_ plan: PreEarningsPlan) {
        tools.inputs.mode = plan.mode
        tools.inputs.sellPct = plan.sellPct
        tools.inputs.targetWeightPct = plan.targetWeightPct
        tools.inputs.coverPct = plan.coverPct
    }

    // MARK: - Portfolio

    private var portfolioSummary: PreEarningsPortfolioSummary {
        PreEarningsPortfolio.build(config: config, holdings: tools.holdings, commonMove: tools.commonMove)
    }

    private var portfolioCard: some View {
        ToolCard(
            title: store.t("H. Multiple holdings"),
            subtitle: store.t("Estimate combined outcomes and common price shocks across multiple earnings positions.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        addHolding(useCurrent: false)
                    } label: {
                        Text(store.t("Add holding"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .foregroundStyle(AppTheme.accentStrong(scheme))
                            .background(AppTheme.accentSoft(scheme), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        addHolding(useCurrent: true)
                    } label: {
                        Text(store.t("Add current position"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .foregroundStyle(AppTheme.accentStrong(scheme))
                            .background(AppTheme.accentSoft(scheme), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if !tools.holdings.isEmpty {
                        Button {
                            tools.holdings = []
                        } label: {
                            Text(store.t("Clear all"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.down)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(store.t("Ticker for journal / current row"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.muted(scheme))
                        TextField(store.t("Ticker"), text: $ticker)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.characters)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(AppTheme.surface2(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    ToolNumberField(
                        label: store.t("Common move (%)"),
                        value: $tools.commonMove,
                        suffix: "%",
                        fractionDigits: 0...2
                    )
                }

                ForEach($tools.holdings) { $holding in
                    holdingEditor($holding)
                }

                if tools.holdings.isEmpty {
                    ToolNote(text: store.t("No holdings yet. Add one to begin."))
                } else {
                    let summary = portfolioSummary

                    ToolSubhead(text: store.t("Per-holding results and total"))
                    ToolTableView {
                        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                            GridRow {
                                ToolHeaderCell(text: store.t("Ticker"))
                                ToolHeaderCell(text: store.t("Position value"))
                                ToolHeaderCell(text: store.t("Sold"))
                                ToolHeaderCell(text: store.t("Move"))
                                ToolHeaderCell(text: store.t("Hold"))
                                ToolHeaderCell(text: store.t("Trim"))
                                ToolHeaderCell(text: store.t("Cover"))
                                ToolHeaderCell(text: store.t("Trim - hold"))
                                ToolHeaderCell(text: store.t("Cover - hold"))
                            }
                            ForEach(summary.rows) { row in
                                GridRow {
                                    ToolBodyCell(text: row.holding.ticker.isEmpty ? "—" : row.holding.ticker)
                                    ToolBodyCell(text: ToolFormat.money(row.holding.shares * row.holding.price, store.language))
                                    ToolBodyCell(text: ToolFormat.shares(row.sold, store.language))
                                    ToolBodyCell(text: ToolFormat.signedPercent(row.move * 100, store.language))
                                    deltaCell(row.outcome.dHold)
                                    deltaCell(row.outcome.dNo)
                                    deltaCell(row.outcome.dCov)
                                    deltaCell(row.outcome.vsNo)
                                    deltaCell(row.outcome.vsCov)
                                }
                            }
                            GridRow {
                                ToolBodyCell(text: store.t("Total"), strong: true)
                                ToolBodyCell(text: ToolFormat.money(summary.totals.value, store.language), strong: true)
                                ToolBodyCell(text: "")
                                ToolBodyCell(text: "")
                                deltaCell(summary.totals.dHold)
                                deltaCell(summary.totals.dNo)
                                deltaCell(summary.totals.dCov)
                                deltaCell(summary.totals.vsNo)
                                deltaCell(summary.totals.vsCov)
                            }
                        }
                    }

                    ToolSubhead(text: store.t("Common portfolio shocks"))
                    ToolTableView {
                        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                            GridRow {
                                ToolHeaderCell(text: store.t("Outcome"))
                                ForEach(summary.shocks) { shock in
                                    ToolHeaderCell(text: ToolFormat.signedPercent(shock.move, store.language, digits: 0))
                                }
                            }
                            ForEach(shockLabels, id: \.0) { field, label in
                                GridRow {
                                    ToolBodyCell(text: label)
                                    ForEach(summary.shocks) { shock in
                                        deltaCell(shockValue(shock, field))
                                    }
                                }
                            }
                        }
                    }

                    if config.NAV > 0 && summary.totals.value > config.NAV {
                        ToolNote(text: store.t("The listed holdings exceed the portfolio value in section 1. Check the inputs."), tone: AppTheme.down)
                    }
                }
            }
        }
    }

    private var shockLabels: [(String, String)] {
        [
            ("dHold", store.t("Hold")),
            ("dNo", store.t("Trim")),
            ("dCov", store.t("Trim + cover")),
            ("vsNo", store.t("Trim - hold")),
            ("vsCov", store.t("Cover - hold")),
        ]
    }

    private func shockValue(_ shock: PreEarningsPortfolioShock, _ field: String) -> Double {
        switch field {
        case "dHold": return shock.dHold
        case "dNo": return shock.dNo
        case "dCov": return shock.dCov
        case "vsNo": return shock.vsNo
        default: return shock.vsCov
        }
    }

    private func holdingEditor(_ holding: Binding<PreEarningsHolding>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(store.t("Ticker"), text: holding.ticker)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AppTheme.surface2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Button {
                    tools.holdings.removeAll { $0.id == holding.wrappedValue.id }
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(AppTheme.down)
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 8)], spacing: 8) {
                ToolNumberField(label: store.t("Shares"), value: holding.shares, fractionDigits: 0...4)
                ToolNumberField(label: store.t("Cost"), value: holding.cost, fractionDigits: 0...2)
                ToolNumberField(label: store.t("Current price"), value: holding.price, fractionDigits: 0...2)
                ToolNumberField(label: store.t("% sell"), value: holding.sellPct, suffix: "%", fractionDigits: 0...2)
                ToolNumberField(label: store.t("% cover"), value: holding.coverPct, suffix: "%", fractionDigits: 0...2)
            }

            Toggle(store.t("Own move %"), isOn: Binding(
                get: { holding.wrappedValue.movePct != nil },
                set: { on in holding.wrappedValue.movePct = on ? 0 : nil }
            ))
            .font(.caption)

            if holding.wrappedValue.movePct != nil {
                ToolNumberField(
                    label: store.t("Own move %"),
                    value: Binding(
                        get: { holding.wrappedValue.movePct ?? 0 },
                        set: { holding.wrappedValue.movePct = $0 }
                    ),
                    suffix: "%",
                    fractionDigits: 0...2
                )
            }
        }
        .padding(12)
        .background(AppTheme.surface2(scheme).opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func addHolding(useCurrent: Bool) {
        let holding: PreEarningsHolding
        if useCurrent {
            holding = PreEarningsHolding(
                id: UUID().uuidString.lowercased(),
                ticker: ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                shares: tools.inputs.shares,
                cost: tools.inputs.cost,
                price: tools.inputs.price,
                sellPct: model.sEff * 100,
                coverPct: tools.inputs.coverPct,
                movePct: nil
            )
        } else {
            holding = PreEarningsHolding(
                id: UUID().uuidString.lowercased(),
                ticker: "",
                shares: 0,
                cost: 0,
                price: 0,
                sellPct: 30,
                coverPct: 100,
                movePct: nil
            )
        }
        tools.holdings.append(holding)
    }

    // MARK: - Journal

    private var journalStats: (count: Int, trimWins: Int, coverWins: Int, trimTotal: Double, coverTotal: Double, expectedAverage: Double?, actualAverage: Double?) {
        let entries = tools.journal
        let withExpected = entries.filter { $0.expectedDelta != nil }
        return (
            entries.count,
            entries.filter { $0.trimDelta > 0 }.count,
            entries.filter { $0.coverDelta > 0 }.count,
            entries.reduce(0) { $0 + $1.trimDelta },
            entries.reduce(0) { $0 + $1.coverDelta },
            withExpected.isEmpty ? nil : withExpected.reduce(0) { $0 + ($1.expectedDelta ?? 0) } / Double(withExpected.count),
            withExpected.isEmpty ? nil : withExpected.reduce(0) { $0 + $1.trimDelta } / Double(withExpected.count)
        )
    }

    private var journalCard: some View {
        ToolCard(
            title: store.t("I. Actual-results journal"),
            subtitle: store.t("Record post-earnings outcomes to assess the strategy over time.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField(store.t("Ticker"), text: $ticker)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.surface2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    DatePicker("", selection: $journalDate, displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.locale, Locale(identifier: store.language == .vi ? "vi_VN" : "en_US"))
                }
                TextField(store.t("Note"), text: $journalNote)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(AppTheme.surface2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 8) {
                    Button {
                        addJournalEntry()
                    } label: {
                        Text(store.t("Log current outcome"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .foregroundStyle(.white)
                            .background(AppTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button {
                        exportJournalCSV()
                    } label: {
                        Text(store.t("Export CSV"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.accentStrong(scheme))
                    }
                    .buttonStyle(.plain)
                }

                let stats = journalStats
                if stats.count > 0 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ToolTileView(label: store.t("Entries"), value: "\(stats.count)")
                        ToolTileView(
                            label: store.t("Trim-only wins"),
                            value: "\(Int((Double(stats.trimWins) / Double(stats.count) * 100).rounded()))%",
                            sub: "\(stats.trimWins)/\(stats.count)"
                        )
                        ToolTileView(
                            label: store.t("Trim + cover wins"),
                            value: "\(Int((Double(stats.coverWins) / Double(stats.count) * 100).rounded()))%",
                            sub: "\(stats.coverWins)/\(stats.count)"
                        )
                        ToolTileView(
                            label: store.t("Total trim-only difference"),
                            value: ToolFormat.signedMoney(stats.trimTotal, store.language),
                            tone: stats.trimTotal > 0 ? AppTheme.up : stats.trimTotal < 0 ? AppTheme.down : nil
                        )
                        ToolTileView(
                            label: store.t("Total with-cover difference"),
                            value: ToolFormat.signedMoney(stats.coverTotal, store.language),
                            tone: stats.coverTotal > 0 ? AppTheme.up : stats.coverTotal < 0 ? AppTheme.down : nil
                        )
                        if let expected = stats.expectedAverage {
                            ToolTileView(
                                label: store.t("Average expected / actual"),
                                value: ToolFormat.signedMoney(expected, store.language),
                                sub: ToolFormat.signedMoney(stats.actualAverage ?? 0, store.language)
                            )
                        }
                    }
                }

                if tools.journal.isEmpty {
                    ToolNote(text: store.t("No entries yet. Enter an actual post-earnings price, then log the result."))
                } else {
                    ToolTableView {
                        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                            GridRow {
                                ToolHeaderCell(text: store.t("Date"))
                                ToolHeaderCell(text: store.t("Ticker"))
                                ToolHeaderCell(text: store.t("Sold / covered"))
                                ToolHeaderCell(text: store.t("Sell price"))
                                ToolHeaderCell(text: store.t("Post price"))
                                ToolHeaderCell(text: store.t("Cover price"))
                                ToolHeaderCell(text: store.t("Trim - hold"))
                                ToolHeaderCell(text: store.t("Cover - hold"))
                                ToolHeaderCell(text: "EV")
                                ToolHeaderCell(text: store.t("Note"))
                                ToolHeaderCell(text: "")
                            }
                            ForEach(tools.journal) { entry in
                                GridRow {
                                    ToolBodyCell(text: entry.date)
                                    ToolBodyCell(text: entry.ticker)
                                    ToolBodyCell(text: "\(ToolFormat.shares(entry.sold, store.language)) / \(ToolFormat.shares(entry.coverQty, store.language))")
                                    ToolBodyCell(text: ToolFormat.money(entry.sellPrice, store.language))
                                    ToolBodyCell(text: "\(ToolFormat.money(entry.postPrice, store.language)) (\(ToolFormat.signedPercent(entry.movePct, store.language)))")
                                    ToolBodyCell(text: entry.coverQty > 0 ? ToolFormat.money(entry.coverPrice, store.language) : "—")
                                    deltaCell(entry.trimDelta)
                                    deltaCell(entry.coverDelta)
                                    ToolBodyCell(text: entry.expectedDelta.map { ToolFormat.signedMoney($0, store.language) } ?? "—")
                                    ToolBodyCell(text: entry.note.isEmpty ? "—" : entry.note)
                                    Button {
                                        tools.journal.removeAll { $0.id == entry.id }
                                    } label: {
                                        Text(store.t("Delete"))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(AppTheme.down)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .commaSeparatedText,
            defaultFilename: "pre-earnings-journal.csv"
        ) { result in
            if case .failure = result {
                store.showToast(store.t("Export failed."), error: true)
            }
        }
    }

    private func addJournalEntry() {
        guard tools.inputs.postPrice > 0 else {
            message = store.t("Enter the actual post-earnings price before logging.")
            return
        }
        guard model.sold > 0 else {
            message = store.t("The current plan has no shares to sell.")
            return
        }
        let expectedDelta = scenarioSet.total > 0
            ? zip(scenarioSet.rows, scenarioSet.rows.map {
                PreEarnings.evalSold(config, sold: model.sold, covRatio: config.cov, price: $0.price)
            }).reduce(0) { $0 + $1.0.weight * $1.1.vsNo }
            : nil
        let entry = PreEarningsJournalEntry(
            id: UUID().uuidString.lowercased(),
            date: DateText.iso(journalDate),
            ticker: ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().isEmpty
                ? store.t("(no ticker)")
                : ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            note: journalNote.trimmingCharacters(in: .whitespacesAndNewlines),
            shares: config.N,
            cost: config.C,
            sold: model.sold,
            sellPrice: model.Ps,
            coverQty: model.buyQty,
            coverPrice: model.Pc,
            postPrice: model.post,
            movePct: model.mEff * 100,
            trimDelta: model.vsNo,
            coverDelta: model.vsCov,
            expectedDelta: expectedDelta
        )
        tools.journal.insert(entry, at: 0)
        journalNote = ""
        message = store.t("Result added to the journal.")
    }

    private func exportJournalCSV() {
        var rows: [[String]] = [[
            store.t("Date"), store.t("Ticker"), store.t("Shares"), store.t("Cost"),
            store.t("Shares sold"), store.t("Sell price"), store.t("Shares covered"),
            store.t("Cover price"), store.t("Post-earnings price"), store.t("Move (%)"),
            store.t("Trim vs hold"), store.t("Trim + cover vs hold"),
            store.t("Expected value"), store.t("Note"),
        ]]
        for entry in tools.journal {
            rows.append([
                entry.date,
                entry.ticker,
                String(format: "%.0f", entry.shares),
                String(format: "%.2f", entry.cost),
                String(format: "%.0f", entry.sold),
                String(format: "%.2f", entry.sellPrice),
                String(format: "%.0f", entry.coverQty),
                String(format: "%.2f", entry.coverPrice),
                String(format: "%.2f", entry.postPrice),
                String(format: "%.2f", entry.movePct),
                String(format: "%.2f", entry.trimDelta),
                String(format: "%.2f", entry.coverDelta),
                entry.expectedDelta.map { String(format: "%.2f", $0) } ?? "",
                entry.note,
            ])
        }
        func cell(_ value: String) -> String {
            "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        let csv = "\u{FEFF}" + rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n")
        exportDocument = ToolsFileDocument(data: Data(csv.utf8))
        showExporter = true
    }

    // MARK: - Guide

    private var guideCard: some View {
        ToolCard(title: store.t("J. How to read the results")) {
            VStack(alignment: .leading, spacing: 8) {
                guideLine(store.t("If the price falls after earnings, trimming may preserve cash and reduce exposure to the decline."))
                guideLine(store.t("If the price rises, trimmed shares miss some upside; buying back higher reduces the benefit of the round trip."))
                guideLine(store.t("Cover means buying back shares previously sold. Partial cover retains cash but reduces exposure to further upside."))
                guideLine(store.t("Expected value depends on the probabilities and moves you enter. Suggested trims are modeling aids, not forecasts or investment advice."))
                guideLine(store.t("The model assumes fills as entered and excludes liquidity, slippage, tick size, and dividends. T+ is only a risk indicator."))
                guideLine(store.t("This data is stored on this device. Export a JSON backup from the menu to preserve plans, holdings, and journal entries across devices."))
            }
        }
    }

    private func guideLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .foregroundStyle(AppTheme.accentStrong(scheme))
            Text(text)
                .font(.caption)
                .foregroundStyle(AppTheme.muted(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func deltaCell(_ value: Double) -> some View {
        ToolDeltaText(value: value, language: store.language)
            .frame(width: 96, alignment: .trailing)
    }
}
