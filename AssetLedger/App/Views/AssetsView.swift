import SwiftUI

struct AssetsView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case assets
        case liabilities
        var id: String { rawValue }
        func title(_ language: AppLanguage) -> String {
            L10n.text(self == .assets ? "Assets" : "Liabilities", language)
        }
    }

    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var mode: Mode = .assets
    @State private var showArchived = false
    @State private var assetEditor: AssetEditorTarget?
    @State private var liabilityEditor: LiabilityEditorTarget?
    @State private var pendingDeleteAsset: Asset?
    @State private var pendingDeleteLiability: Liability?

    private func assets(in group: AssetGroup) -> [Asset] {
        store.data.assets
            .filter { $0.group == group && (showArchived || !$0.archived) }
            .sorted { $0.value > $1.value }
    }

    private func liabilities(in term: LiabilityTerm) -> [Liability] {
        store.data.liabilities.filter { $0.term == term }.sorted { $0.amount > $1.amount }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                Picker("", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.title(store.language)).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if mode == .assets {
                    assetsSection
                } else {
                    liabilitiesSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t(mode == .assets ? "Assets" : "Liabilities"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Toggle(isOn: $showArchived) {
                        Label(store.t(showArchived ? "Hide archived" : "Show archived"), systemImage: "archivebox")
                    }
                    Button {
                        Task { await store.refreshPrices() }
                    } label: {
                        Label(store.t("Refresh prices"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.isRefreshing)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if mode == .assets {
                        assetEditor = .new
                    } else {
                        liabilityEditor = .new
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(store.t(mode == .assets ? "Add asset" : "Add liability"))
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
        .alert(
            store.t("Delete asset?"),
            isPresented: Binding(
                get: { pendingDeleteAsset != nil },
                set: { if !$0 { pendingDeleteAsset = nil } }
            ),
            presenting: pendingDeleteAsset
        ) { asset in
            Button(store.t("Delete"), role: .destructive) {
                store.deleteAsset(asset.id)
                pendingDeleteAsset = nil
            }
            Button(store.t("Cancel"), role: .cancel) { pendingDeleteAsset = nil }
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

    private var assetsSection: some View {
        VStack(spacing: 14) {
            if store.activeAssets.isEmpty && !showArchived {
                EmptyStateCard(
                    icon: "wallet.pass",
                    title: store.t("No assets yet"),
                    message: store.t("Add your first asset"),
                    actionTitle: store.t("Add asset")
                ) {
                    assetEditor = .new
                }
            } else {
                ForEach(AssetGroup.allCases, id: \.self) { group in
                    let items = assets(in: group)
                    if !items.isEmpty {
                        AppCard(padding: 0) {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 12) {
                                    GroupDot(group: group, size: 8)
                                        .frame(width: 14)
                                    Text(group.label(store.language))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.ink(scheme))
                                    Spacer()
                                    MoneyText(
                                        value: items.reduce(0) { $0 + $1.value },
                                        language: store.language,
                                        size: 13,
                                        weight: .semibold,
                                        color: AppTheme.muted(scheme)
                                    )
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 14)

                                Divider().padding(.horizontal, 14)

                                ForEach(items) { asset in
                                    AssetRow(
                                        asset: asset,
                                        language: store.language,
                                        onEdit: { assetEditor = .edit(asset) },
                                        onArchive: { store.toggleArchive(asset.id) },
                                        onDelete: { pendingDeleteAsset = asset }
                                    )
                                    if asset.id != items.last?.id {
                                        Divider().padding(.leading, 40)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var liabilitiesSection: some View {
        VStack(spacing: 14) {
            if store.data.liabilities.isEmpty {
                EmptyStateCard(
                    icon: "creditcard",
                    title: store.t("No liabilities yet"),
                    message: store.t("Borrowings and other debt reduce net worth."),
                    actionTitle: store.t("Add liability")
                ) {
                    liabilityEditor = .new
                }
            } else {
                AppCard {
                    HStack {
                        Text(store.t("Total liabilities"))
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.muted(scheme))
                        Spacer()
                        MoneyText(
                            value: LedgerMath.totalLiabilitiesOf(store.data.liabilities),
                            language: store.language,
                            size: 20,
                            weight: .bold,
                            color: AppTheme.down
                        )
                    }
                }
                ForEach(LiabilityTerm.allCases, id: \.self) { term in
                    let items = liabilities(in: term)
                    if !items.isEmpty {
                        AppCard(padding: 0) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(term.label(store.language))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.ink(scheme))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 14)
                                Divider().padding(.horizontal, 14)
                                ForEach(items) { liability in
                                    liabilityRow(liability)
                                    if liability.id != items.last?.id {
                                        Divider().padding(.leading, 18)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func liabilityRow(_ liability: Liability) -> some View {
        HStack(spacing: 8) {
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
                        if let note = liability.note, !note.isEmpty {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(AppTheme.muted(scheme))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    MoneyText(value: liability.amount, language: store.language, size: 15, weight: .semibold)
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
}
