import SwiftUI
import Charts
import UniformTypeIdentifiers

struct ReportsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var selectedPeriod: String?
    @State private var editingSnapshot: Snapshot?
    @State private var showSnapshotEditor = false
    @State private var showDateCapture = false
    @State private var captureDate = Date()
    @State private var captureNote = ""
    @State private var pendingDelete: Snapshot?
    @State private var fromDate = Date()
    @State private var toDate = Date()
    @State private var snapshotsExpanded = true
    @State private var selectedTrendPeriod: String?
    @State private var selectedAllocationGroup: AssetGroup?
    @State private var showPDFExporter = false
    @State private var pdfDocument = PDFExportDocument()

    private var sortedDesc: [Snapshot] { store.sortedSnapshots.reversed() }

    private var selectedTrendSnapshot: Snapshot? {
        guard let selectedTrendPeriod else { return nil }
        return trendSnapshots.first { $0.period == selectedTrendPeriod }
    }

    private var selected: Snapshot? {
        if let selectedPeriod, let match = store.data.snapshots.first(where: { $0.period == selectedPeriod }) {
            return match
        }
        return store.latestSnapshot
    }

    private var previous: Snapshot? {
        guard let selected else { return nil }
        return LedgerMath.previousSnapshot(store.data.snapshots, period: selected.period)
    }

    private var bridge: Bridge? {
        guard let selected else { return nil }
        let flows: Flows
        if let range = LedgerMath.quarterRange(for: selected.period) {
            flows = LedgerMath.flowsBetween(store.data.activities, start: range.start, end: range.end)
        } else {
            flows = LedgerMath.flowsBetween(store.data.activities, start: selected.period, end: selected.period)
        }
        return LedgerMath.buildBridge(
            previousTotal: previous.map { LedgerMath.snapshotTotal($0) },
            currentTotal: LedgerMath.snapshotTotal(selected),
            flows: flows
        )
    }

    private var allocation: [AllocationSlice] {
        guard let selected else { return [] }
        return LedgerMath.allocationOf(Totals(total: LedgerMath.snapshotAssetsTotal(selected), groups: selected.groups.values.compactMapKeys { AssetGroup(rawValue: $0) }))
    }

    private var trendSnapshots: [Snapshot] {
        let start = DateText.iso(fromDate)
        let end = DateText.iso(toDate)
        return store.sortedSnapshots.filter {
            let date = Periods.snapshotEndDate($0.period)
            return date >= start && date <= end
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                pdfCard

                if store.data.snapshots.isEmpty {
                    EmptyStateCard(
                        icon: "chart.bar",
                        title: store.t("No snapshots yet"),
                        message: store.t("Capture your current assets for a specific date, save this quarter, or add past periods."),
                        actionTitle: store.t("Capture current quarter")
                    ) {
                        store.captureSnapshot(period: store.currentPeriod)
                        store.showToast(store.t("Capture current quarter"))
                    }
                    Button(store.t("Add past period")) {
                        editingSnapshot = nil
                        showSnapshotEditor = true
                    }
                    .buttonStyle(.bordered)
                } else {
                    if let selected, let bridge {
                        reportHero(selected: selected, bridge: bridge)
                        bridgeCard(bridge: bridge)
                    }

                    trendCard
                    snapshotsCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { _ in selectedAllocationGroup = nil }
        )
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t("Reports"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        captureDate = Date()
                        showDateCapture = true
                    } label: {
                        Label(store.t("Capture by date"), systemImage: "calendar")
                    }
                    Button {
                        store.captureSnapshot(period: store.currentPeriod)
                        store.showToast(store.t("Capture current quarter"))
                    } label: {
                        Label(
                            store.t(store.data.snapshots.contains { $0.period == store.currentPeriod } ? "Update current quarter" : "Capture current quarter"),
                            systemImage: "checkmark.seal"
                        )
                    }
                    Button {
                        editingSnapshot = nil
                        showSnapshotEditor = true
                    } label: {
                        Label(store.t("Add past period"), systemImage: "plus")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            if selectedPeriod == nil { selectedPeriod = store.latestSnapshot?.period }
            configureDateRange()
        }
        .onChange(of: store.data.snapshots) { _, _ in
            if selectedPeriod == nil { selectedPeriod = store.latestSnapshot?.period }
            configureDateRange()
        }
        .fileExporter(
            isPresented: $showPDFExporter,
            document: pdfDocument,
            contentType: .pdf,
            defaultFilename: "asset-ledger-balance-sheet-\(DateText.todayISO()).pdf"
        ) { result in
            if case .success = result {
                store.showToast(store.t("PDF exported"))
            }
        }
        .sheet(isPresented: $showSnapshotEditor) {
            SnapshotEditorView(snapshot: editingSnapshot) { period, groups, liabilities, note in
                if var existing = editingSnapshot {
                    existing.period = period
                    existing.groups = groups
                    existing.liabilities = liabilities
                    existing.total = groups.total - liabilities
                    existing.note = note
                    store.updateManualSnapshot(existing)
                } else {
                    store.saveManualSnapshot(period: period, groups: groups, liabilities: liabilities, note: note)
                }
                selectedPeriod = period
                showSnapshotEditor = false
            }
        }
        .sheet(isPresented: $showDateCapture) {
            NavigationStack {
                Form {
                    DateField(label: store.t("Date"), date: $captureDate, language: store.language, style: .formRow)
                    TextField(store.t("Note"), text: $captureNote, axis: .vertical)
                }
                .formStyle(.grouped)
                .keyboardDismissOnTapOutside()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(store.t("Cancel")) { showDateCapture = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(store.t("Save")) {
                            let period = DateText.iso(captureDate)
                            store.captureSnapshot(period: period, note: captureNote.isEmpty ? nil : captureNote)
                            selectedPeriod = period
                            captureNote = ""
                            showDateCapture = false
                            store.showToast(store.t("Captured"))
                        }
                    }
                }
            }
        }
        .alert(
            store.t("Delete snapshot?"),
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { snapshot in
            Button(store.t("Delete"), role: .destructive) {
                store.deleteSnapshot(snapshot.id)
                if selectedPeriod == snapshot.period { selectedPeriod = store.latestSnapshot?.period }
                pendingDelete = nil
            }
            Button(store.t("Cancel"), role: .cancel) { pendingDelete = nil }
        } message: { snapshot in
            Text(Periods.snapshotLabel(snapshot.period, store.language))
        }
    }

    private func configureDateRange() {
        guard let first = store.sortedSnapshots.first, let last = store.sortedSnapshots.last else { return }
        if let date = DateText.parseISO(Periods.snapshotEndDate(first.period)) { fromDate = date }
        if let date = DateText.parseISO(Periods.snapshotEndDate(last.period)) { toDate = date }
    }

    private func axisLabel(_ period: String) -> String {
        if Periods.isValidPeriod(period) {
            return Periods.periodLabel(period, store.language)
        }
        return DateText.short(period, store.language)
    }

    private func reportHero(selected: Snapshot, bridge: Bridge) -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Periods.snapshotLabel(selected.period, store.language))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.muted(scheme))
                        MoneyText(value: LedgerMath.snapshotTotal(selected), language: store.language, size: 30, weight: .bold)
                        HStack(spacing: 6) {
                            Text(store.t(selected.origin == .captured ? "Captured" : "Manual"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(selected.origin == .captured ? AppTheme.accentStrong(scheme) : Color.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.surface2(scheme))
                                .clipShape(Capsule())
                            Text(DateText.dateTime(selected.createdAt, store.language))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.muted(scheme))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Menu {
                        ForEach(sortedDesc) { snapshot in
                            Button(Periods.snapshotLabel(snapshot.period, store.language)) {
                                selectedPeriod = snapshot.period
                            }
                        }
                    } label: {
                        Label(store.t("Period"), systemImage: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(AppTheme.surface2(scheme))
                            .clipShape(Capsule())
                    }
                    .fixedSize()
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.t("Change from previous"))
                            .font(.caption2)
                            .foregroundStyle(AppTheme.muted(scheme))
                        if let change = bridge.change {
                            Text(Money.format(change, store.language, signed: true))
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(change >= 0 ? AppTheme.up : AppTheme.down)
                        } else {
                            Text(store.t("First recorded period"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppTheme.muted(scheme))
                        }
                    }
                    Spacer()
                    if let note = selected.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted(scheme))
                            .multilineTextAlignment(.trailing)
                            .lineLimit(3)
                    }
                }

                if LedgerMath.snapshotAssetsTotal(selected) > 0 {
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(
                            title: store.t("Allocation"),
                            subtitle: store.t("Share of total assets by group")
                        )
                        AllocationBreakdown(
                            slices: allocation,
                            total: LedgerMath.snapshotAssetsTotal(selected),
                            language: store.language,
                            diameter: sizeClass == .compact ? 150 : 170,
                            selectedGroup: $selectedAllocationGroup
                        )
                    }
                }

                reportActions
            }
        }
        .onTapGesture { selectedAllocationGroup = nil }
    }

    private var reportActions: some View {
        let updateTitle = store.t(
            store.data.snapshots.contains { $0.period == store.currentPeriod }
                ? "Update current quarter"
                : "Capture current quarter"
        )
        return Group {
            if sizeClass == .compact {
                VStack(spacing: 8) {
                    updateQuarterButton(updateTitle)
                    addPastPeriodButton
                }
            } else {
                HStack(spacing: 10) {
                    updateQuarterButton(updateTitle)
                    addPastPeriodButton
                }
            }
        }
    }

    private func updateQuarterButton(_ title: String) -> some View {
        Button {
            store.captureSnapshot(period: store.currentPeriod)
            selectedPeriod = store.currentPeriod
            store.showToast(store.t("Capture current quarter"))
        } label: {
            Label(title, systemImage: "checkmark.seal")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(AppTheme.accent)
    }

    private var addPastPeriodButton: some View {
        Button {
            editingSnapshot = nil
            showSnapshotEditor = true
        } label: {
            Label(store.t("Add past period"), systemImage: "plus")
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }

    private var pdfCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(
                    title: store.t("PDF reports"),
                    subtitle: store.t("Export the current balance sheet as a PDF file.")
                )
                Button {
                    exportBalanceSheetPDF()
                } label: {
                    Label(store.t("Export balance sheet PDF"), systemImage: "doc.richtext")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
            }
        }
    }

    private func exportBalanceSheetPDF() {
        pdfDocument = PDFExportDocument(
            data: BalanceSheetPDF.render(data: store.data, language: store.language)
        )
        showPDFExporter = true
    }

    private var trendCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: store.t("Trend"), subtitle: store.t("Asset composition across snapshots"))
                HStack(spacing: 10) {
                    DateField(label: store.t("From date"), date: $fromDate, language: store.language, style: .inline)
                    Text("→").foregroundStyle(AppTheme.muted(scheme))
                    DateField(label: store.t("To date"), date: $toDate, language: store.language, style: .inline)
                }
                if trendSnapshots.isEmpty {
                    Text(store.t("No snapshots found in this date range."))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted(scheme))
                        .padding(.vertical, 20)
                } else {
                    Chart {
                        ForEach(trendSnapshots) { snapshot in
                            ForEach(AssetGroup.allCases, id: \.self) { group in
                                BarMark(
                                    x: .value(store.t("Period"), axisLabel(snapshot.period)),
                                    y: .value(store.t("Value"), snapshot.groups[group])
                                )
                                .foregroundStyle(by: .value(store.t("Group"), group.label(store.language)))
                                .opacity(
                                    selectedTrendPeriod == nil || selectedTrendPeriod == snapshot.period
                                        ? 1
                                        : 0.35
                                )
                            }
                        }
                    }
                    .chartForegroundStyleScale(
                        domain: AssetGroup.allCases.map { $0.label(store.language) },
                        range: AssetGroup.allCases.map { Color(hex: $0.colorHex) }
                    )
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let amount = value.as(Double.self) {
                                    Text(Money.format(Int(amount), store.language, compact: true, currency: false))
                                        .font(.caption2)
                                }
                            }
                        }
                    }
                    .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
                    .frame(height: 240)
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .gesture(
                                    SpatialTapGesture()
                                        .onEnded { event in
                                            guard let plotFrame = proxy.plotFrame,
                                                  !trendSnapshots.isEmpty else { return }
                                            let frame = geometry[plotFrame]
                                            let x = event.location.x - frame.minX
                                            let y = event.location.y - frame.minY
                                            guard x >= 0, x <= frame.width,
                                                  y >= 0, y <= frame.height else { return }
                                            let index = min(
                                                trendSnapshots.count - 1,
                                                max(0, Int((x / frame.width) * CGFloat(trendSnapshots.count)))
                                            )
                                            withAnimation(.easeInOut(duration: 0.18)) {
                                                selectedTrendPeriod = trendSnapshots[index].period
                                            }
                                        }
                                )
                        }
                    }

                    if let selectedTrendSnapshot {
                        trendDetail(selectedTrendSnapshot)
                    } else {
                        Text(store.t("Tap a bar to see details."))
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted(scheme))
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
        }
    }

    private func trendDetail(_ snapshot: Snapshot) -> some View {
        let total = LedgerMath.snapshotAssetsTotal(snapshot)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Periods.snapshotLabel(snapshot.period, store.language))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.ink(scheme))
                    Text(store.t("Total assets"))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.muted(scheme))
                }
                Spacer()
                MoneyText(value: total, language: store.language, size: 15, weight: .bold)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedTrendPeriod = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppTheme.muted(scheme))
                }
                .buttonStyle(.plain)
            }

            Divider()

            ForEach(AssetGroup.allCases, id: \.self) { group in
                let value = snapshot.groups[group]
                if value > 0 {
                    HStack(spacing: 7) {
                        GroupDot(group: group, size: 8)
                        Text(group.label(store.language))
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted(scheme))
                        Spacer()
                        Text(Money.format(value, store.language))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.ink(scheme))
                        Text(Money.percent(total > 0 ? Double(value) / Double(total) : 0, store.language))
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.muted(scheme))
                            .frame(width: 46, alignment: .trailing)
                    }
                }
            }

            HStack {
                Text(store.t("Net worth"))
                    .font(.caption)
                    .foregroundStyle(AppTheme.muted(scheme))
                Spacer()
                MoneyText(
                    value: LedgerMath.snapshotTotal(snapshot),
                    language: store.language,
                    size: 12,
                    weight: .semibold,
                    color: AppTheme.muted(scheme)
                )
            }
            .padding(.top, 2)
        }
        .padding(12)
        .background(AppTheme.surface2(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func bridgeCard(bridge: Bridge) -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: store.t("Change in net worth"))
                ValueRow(label: store.t("Savings"), value: Money.format(bridge.savings, store.language, signed: true), tone: bridge.savings >= 0 ? AppTheme.up : AppTheme.down)
                ValueRow(label: store.t("Passive income"), value: Money.format(bridge.flows.passiveIncome, store.language, signed: true), tone: AppTheme.up)
                ValueRow(label: store.t("Valuation and other"), value: bridge.valuationAndOther.map { Money.format($0, store.language, signed: true) } ?? "—", strong: true, tone: (bridge.valuationAndOther ?? 0) >= 0 ? AppTheme.ink(scheme) : AppTheme.down)
                Divider()
                ValueRow(label: store.t("Change in net worth"), value: bridge.change.map { Money.format($0, store.language, signed: true) } ?? "—", strong: true, tone: (bridge.change ?? 0) >= 0 ? AppTheme.up : AppTheme.down)
                ValueRow(label: store.t("Principal repaid"), value: Money.format(bridge.flows.principalRepaid, store.language, signed: true), tone: AppTheme.muted(scheme))
            }
        }
    }

    private var snapshotsCard: some View {
        AppCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    CardTitle(title: store.t("All snapshots"))
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            snapshotsExpanded.toggle()
                        }
                    } label: {
                        Label(
                            store.t(snapshotsExpanded ? "Hide all periods" : "Show all periods"),
                            systemImage: snapshotsExpanded ? "chevron.up" : "chevron.down"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accentStrong(scheme))
                }
                .padding(18)

                if snapshotsExpanded {
                    Divider().padding(.horizontal, 14)
                    ForEach(sortedDesc) { snapshot in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Periods.snapshotLabel(snapshot.period, store.language))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppTheme.ink(scheme))
                                Text(store.t(snapshot.origin == .captured ? "Captured" : "Manual"))
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.muted(scheme))
                            }
                            Spacer()
                            MoneyText(value: LedgerMath.snapshotTotal(snapshot), language: store.language, size: 14, weight: .semibold)
                            Menu {
                                if snapshot.origin == .manual {
                                    Button {
                                        editingSnapshot = snapshot
                                        showSnapshotEditor = true
                                    } label: {
                                        Label(store.t("Edit"), systemImage: "pencil")
                                    }
                                }
                                Button(role: .destructive) {
                                    pendingDelete = snapshot
                                } label: {
                                    Label(store.t("Delete"), systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(AppTheme.muted(scheme))
                                    .frame(width: 26)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                        .onTapGesture { selectedPeriod = snapshot.period }
                        if snapshot.id != sortedDesc.last?.id {
                            Divider().padding(.leading, 18)
                        }
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }
}

private extension Dictionary where Key == String, Value == Int {
    func compactMapKeys<T: Hashable>(_ transform: (String) -> T?) -> [T: Int] {
        var result: [T: Int] = [:]
        for (key, value) in self {
            if let newKey = transform(key) { result[newKey] = value }
        }
        return result
    }
}
