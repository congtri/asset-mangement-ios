import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var selection: AppSection

    @State private var assetEditor: AssetEditorTarget?
    @State private var liabilityEditor: LiabilityEditorTarget?
    @State private var pendingDelete: Asset?
    @State private var pendingDeleteLiability: Liability?
    @State private var activityEditor: ActivityEditorTarget?
    @State private var selectedAllocationGroup: AssetGroup?
    @State private var showSettings = false

    private var totals: Totals { LedgerMath.totalsOf(store.data.assets) }
    private var slices: [AllocationSlice] { LedgerMath.allocationOf(totals) }
    private var balance: BalanceSheet { store.balanceSheet }
    private var today: String { DateText.display(DateText.todayISO(), store.language) }

    private var groupedAssets: [(AssetGroup, [Asset])] {
        AssetGroup.allCases.compactMap { group in
            let items = store.activeAssets.filter { $0.group == group }
            return items.isEmpty ? nil : (group, items)
        }
    }

    private func assets(in group: AssetGroup) -> [Asset] {
        store.activeAssets.filter { $0.group == group }
    }

    private var snapshotChange: Int? {
        guard let latest = store.latestSnapshot else { return nil }
        return balance.netWorth - latest.total
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                Text(today)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.muted(scheme))
                    .frame(maxWidth: .infinity, alignment: .leading)

                netWorthCard
                statsRow
                allocationCard
                liabilitiesCard
                assetsCard
                activityCard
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
        .navigationTitle(store.t("Overview"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        assetEditor = .new
                    } label: {
                        Label(store.t("Add asset"), systemImage: "plus")
                    }
                    Button {
                        liabilityEditor = .new
                    } label: {
                        Label(store.t("Add liability"), systemImage: "creditcard")
                    }
                    Button {
                        store.captureSnapshot(period: store.currentPeriod)
                        store.showToast(store.t("Capture current quarter"))
                    } label: {
                        Label(store.t("Capture current quarter"), systemImage: "checkmark.seal")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await store.refreshPrices() }
                } label: {
                    if store.isRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(store.isRefreshing)
                .accessibilityLabel(store.t("Refresh prices"))
            }
            if sizeClass == .compact {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(store.t("Settings"))
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(store.t("Done")) { showSettings = false }
                        }
                    }
            }
        }
        .sheet(item: $assetEditor) { target in
            AssetEditorView(asset: target.asset) { asset in
                store.upsertAsset(asset)
                assetEditor = nil
            }
        }
        .sheet(item: $liabilityEditor) { target in
            LiabilityEditorView(liability: target.liability) { liability in
                store.upsertLiability(liability)
                liabilityEditor = nil
            }
        }
        .sheet(item: $activityEditor) { target in
            ActivityEditorView(
                activity: target.activity,
                onSave: { activity in
                    store.upsertActivity(activity)
                    activityEditor = nil
                },
                onDelete: {
                    if let activity = target.activity {
                        store.deleteActivity(activity.id)
                    }
                    activityEditor = nil
                }
            )
        }
        .alert(
            store.t("Delete asset?"),
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { asset in
            Button(store.t("Delete"), role: .destructive) {
                store.deleteAsset(asset.id)
                pendingDelete = nil
            }
            Button(store.t("Cancel"), role: .cancel) { pendingDelete = nil }
        } message: { asset in
            Text(String(format: store.t("Delete %@? This cannot be undone."), asset.name))
        }
        .alert(
            store.t("Delete liability?"),
            isPresented: Binding(
                get: { pendingDeleteLiability != nil },
                set: { if !$0 { pendingDeleteLiability = nil } }
            ),
            presenting: pendingDeleteLiability
        ) { liability in
            Button(store.t("Delete"), role: .destructive) {
                store.deleteLiability(liability.id)
                pendingDeleteLiability = nil
            }
            Button(store.t("Cancel"), role: .cancel) { pendingDeleteLiability = nil }
        } message: { liability in
            Text(String(format: store.t("Delete %@? This cannot be undone."), liability.name))
        }
    }

    private var netWorthCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(store.t("Net worth"))
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.78))
                MoneyText(value: balance.netWorth, language: store.language, size: 36, weight: .bold, color: .white)
                HStack(spacing: 7) {
                    if let snapshotChange {
                        if snapshotChange != 0 {
                            Image(systemName: snapshotChange >= 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.system(size: 11, weight: .bold))
                            Text(Money.format(snapshotChange, store.language, signed: true))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        } else {
                            Text(store.t("No change"))
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                        }
                        Text(store.t("vs. last snapshot"))
                            .font(.caption)
                            .opacity(0.78)
                    } else {
                        Text(store.t("Not captured"))
                            .font(.caption)
                            .opacity(0.8)
                    }
                }
                .foregroundStyle(.white.opacity(0.92))
            }
            HStack(spacing: 10) {
                heroStat(store.t("Total assets"), Money.format(totals.total, store.language, compact: true))
                heroStat(store.t("Total liabilities"), Money.format(balance.liabilities, store.language, compact: true))
                heroStat(store.t("Assets tracked"), "\(store.activeAssets.count)")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(hex: 0x0C5C44), Color(hex: 0x13876A)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color(hex: 0x0C5C44).opacity(scheme == .dark ? 0.15 : 0.24), radius: 18, y: 9)
    }

    private func heroStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.66))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statsRow: some View {
        HStack(spacing: 10) {
            StatTile(label: store.t("Groups"), value: "\(groupedAssets.count)/\(AssetGroup.allCases.count)")
            StatTile(label: store.t("Last backup"), value: store.data.settings.lastBackupAt == nil ? store.t("Never") : DateText.short(store.data.settings.lastBackupAt!.prefix(10).description, store.language))
            StatTile(label: store.t("Current quarter"), value: Periods.periodLabel(store.currentPeriod, store.language))
        }
    }

    private var allocationCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: store.t("Allocation"), subtitle: store.t("Share of total assets by group"))
                if totals.total > 0 {
                    AllocationBreakdown(
                        slices: slices,
                        total: totals.total,
                        language: store.language,
                        diameter: 168,
                        selectedGroup: $selectedAllocationGroup
                    )
                } else {
                    Text(store.t("No data"))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            }
        }
        .onTapGesture { selectedAllocationGroup = nil }
    }

    private var assetsCard: some View {
        AppCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionActionHeader(
                    title: store.t("Assets"),
                    subtitle: store.t("Manage assets"),
                    actionTitle: store.t("View all")
                ) {
                    selection = .assets
                }
                .padding(18)

                if groupedAssets.isEmpty {
                    Text(store.t("No assets yet"))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted(scheme))
                        .padding(.horizontal, 18)
                        .padding(.bottom, 18)
                } else {
                    ForEach(AssetGroup.allCases, id: \.self) { group in
                        let items = assets(in: group)
                        if !items.isEmpty {
                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    GroupDot(group: group, size: 8)
                                        .frame(width: 14)
                                    Text(group.label(store.language))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AppTheme.muted(scheme))
                                    Spacer()
                                    MoneyText(
                                        value: items.reduce(0) { $0 + $1.value },
                                        language: store.language,
                                        size: 12,
                                        weight: .semibold,
                                        color: AppTheme.muted(scheme)
                                    )
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 4)
                                .padding(.bottom, 2)

                                ForEach(items) { asset in
                                    AssetRow(
                                        asset: asset,
                                        language: store.language,
                                        onEdit: { assetEditor = .edit(asset) },
                                        onArchive: { store.toggleArchive(asset.id) },
                                        onDelete: { pendingDelete = asset }
                                    )
                                    if asset.id != items.last?.id {
                                        Divider().padding(.leading, 40)
                                    }
                                }
                            }
                            Divider().padding(.leading, 18)
                        }
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private var sortedLiabilities: [Liability] {
        store.data.liabilities.sorted { $0.amount > $1.amount }
    }

    private var liabilitiesCard: some View {
        AppCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionActionHeader(
                    title: store.t("Liabilities"),
                    subtitle: store.data.liabilities.isEmpty
                        ? store.t("No liabilities yet")
                        : Money.format(balance.liabilities, store.language, compact: true),
                    actionTitle: store.t("Add")
                ) {
                    liabilityEditor = .new
                }
                .padding(18)

                if store.data.liabilities.isEmpty {
                    Text(store.t("Borrowings and other debt reduce net worth."))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted(scheme))
                        .padding(.horizontal, 18)
                        .padding(.bottom, 18)
                } else {
                    ForEach(sortedLiabilities) { liability in
                        liabilityRow(liability)
                        if liability.id != sortedLiabilities.last?.id {
                            Divider().padding(.leading, 62)
                        }
                    }

                    Divider()

                    HStack {
                        Text(store.t("Total liabilities"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.ink(scheme))
                        Spacer()
                        MoneyText(
                            value: balance.liabilities,
                            language: store.language,
                            size: 15,
                            weight: .semibold,
                            color: AppTheme.down
                        )
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private func liabilityRow(_ liability: Liability) -> some View {
        HStack(spacing: 6) {
            Button {
                liabilityEditor = .edit(liability)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.down)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.downSoft(scheme))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(liability.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.ink(scheme))
                            .lineLimit(1)
                        Text(liability.term.label(store.language))
                            .font(.caption2)
                            .foregroundStyle(AppTheme.muted(scheme))
                    }
                    Spacer(minLength: 8)
                    MoneyText(
                        value: liability.amount,
                        language: store.language,
                        size: 15,
                        weight: .semibold,
                        color: AppTheme.down
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    liabilityEditor = .edit(liability)
                } label: {
                    Label(store.t("Edit"), systemImage: "pencil")
                }
                Button(role: .destructive) {
                    pendingDeleteLiability = liability
                } label: {
                    Label(store.t("Delete"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(AppTheme.muted(scheme))
                    .frame(width: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 18)
    }

    private var activityCard: some View {
        AppCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionActionHeader(
                    title: store.t("Activity"),
                    subtitle: store.t("This quarter"),
                    actionTitle: store.t("View all")
                ) {
                    selection = .activity
                }
                .padding(18)

                let recent = store.data.activities
                    .sorted { $0.date > $1.date || ($0.date == $1.date && $0.createdAt > $1.createdAt) }
                    .prefix(4)
                if recent.isEmpty {
                    Text(store.t("No activities yet"))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted(scheme))
                        .padding(.horizontal, 18)
                        .padding(.bottom, 18)
                } else {
                    ForEach(Array(recent)) { activity in
                        ActivityRow(
                            activity: activity,
                            language: store.language,
                            assetName: store.data.assets.first { $0.id == activity.assetId }?.name,
                            onEdit: { activityEditor = .edit(activity) },
                            onDelete: { store.deleteActivity(activity.id) }
                        )
                        if activity.id != recent.last?.id {
                            Divider().padding(.leading, 62)
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }
}
