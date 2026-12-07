import Foundation
import SwiftUI
import Combine

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var isError: Bool = false
}

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var data: LedgerData
    @Published var toast: ToastMessage?
    @Published var isRefreshing = false

    private let fileStore: LedgerFileStore
    private var lastSavedData: LedgerData
    private var suppressSyncObservation = false
    lazy var syncManager = CloudSyncManager(host: self)

    init(fileStore: LedgerFileStore = .default, data: LedgerData? = nil) {
        self.fileStore = fileStore
        let loaded = data ?? (try? fileStore.load()) ?? .empty
        self.data = loaded
        self.lastSavedData = loaded
    }

    var language: AppLanguage { data.settings.language }
    var balanceSheet: BalanceSheet {
        LedgerMath.balanceSheetOf(assets: data.assets, liabilities: data.liabilities)
    }
    var activeAssets: [Asset] { LedgerMath.activeAssets(data.assets) }
    var currentPeriod: String { Periods.currentPeriod() }
    var latestSnapshot: Snapshot? { LedgerMath.latestSnapshot(data.snapshots) }
    var sortedSnapshots: [Snapshot] { LedgerMath.sortSnapshots(data.snapshots) }

    func t(_ key: String) -> String { L10n.text(key, language) }

    func showToast(_ text: String, error: Bool = false) {
        toast = ToastMessage(text: text, isError: error)
    }

    func save() {
        let previous = lastSavedData
        lastSavedData = data
        do {
            try fileStore.save(data)
        } catch {
            showToast(t("Save failed. Try again."), error: true)
        }
        guard !suppressSyncObservation, previous != data else { return }
        syncManager.localDataDidChange(previous: previous, current: data)
    }

    // MARK: - iCloud sync

    var currentData: LedgerData { data }

    func startSync() {
        syncManager.start()
    }

    func syncNow() {
        syncManager.syncNow()
    }

    func applySyncedData(_ newData: LedgerData) {
        guard newData != data else { return }
        data = newData
        lastSavedData = newData
        do {
            try fileStore.save(newData)
        } catch {
            showToast(t("Save failed. Try again."), error: true)
        }
    }

    func setLanguage(_ language: AppLanguage) {
        data.settings.language = language
        save()
    }

    func setTheme(_ mode: ThemeMode) {
        data.settings.themeMode = mode
        save()
    }

    func setGoldBasis(_ basis: GoldBasis) {
        data.settings.goldBasis = basis
        save()
    }

    func completeOnboarding() {
        data.settings.onboardingComplete = true
        save()
    }

    // MARK: - Assets

    func upsertAsset(_ asset: Asset) {
        if let index = data.assets.firstIndex(where: { $0.id == asset.id }) {
            data.assets[index] = asset
        } else {
            data.assets.append(asset)
        }
        data.settings.onboardingComplete = true
        save()
        showToast(t("Asset saved"))
    }

    func deleteAsset(_ id: String) {
        data.assets.removeAll { $0.id == id }
        for index in data.activities.indices where data.activities[index].assetId == id {
            data.activities[index].assetId = nil
        }
        save()
        showToast(t("Asset deleted"))
    }

    func toggleArchive(_ id: String) {
        guard let index = data.assets.firstIndex(where: { $0.id == id }) else { return }
        data.assets[index].archived.toggle()
        data.assets[index].updatedAt = ISO8601DateFormatter().string(from: Date())
        let archived = data.assets[index].archived
        save()
        showToast(t(archived ? "Asset archived" : "Asset restored"))
    }

    // MARK: - Stock trade fills

    @discardableResult
    func recordTradeFill(
        _ input: TradeFillInput,
        cash: TradeCashTarget = .external,
        cashDelta: Int = 0
    ) throws -> StockTradeFill {
        var next = data
        let fill = try TradeJournal.record(input, cash: cash, cashDelta: cashDelta, in: &next)
        data = next
        save()
        showToast(
            t(cashDelta != 0 && cash != .external
                ? "Trade fill saved and assets updated."
                : "Trade fill saved and stock holding updated.")
        )
        return fill
    }

    func deleteLatestTradeFill(id: String) throws {
        var next = data
        try TradeJournal.deleteLatest(fillId: id, in: &next)
        data = next
        save()
        showToast(t("Latest trade fill deleted and holding restored."))
    }

    // MARK: - Liabilities
    func upsertLiability(_ liability: Liability) {
        if let index = data.liabilities.firstIndex(where: { $0.id == liability.id }) {
            data.liabilities[index] = liability
        } else {
            data.liabilities.append(liability)
        }
        save()
        showToast(t("Liability saved"))
    }

    func deleteLiability(_ id: String) {
        data.liabilities.removeAll { $0.id == id }
        save()
        showToast(t("Liability deleted"))
    }

    // MARK: - Activities

    func upsertActivity(_ activity: Activity) {
        if let index = data.activities.firstIndex(where: { $0.id == activity.id }) {
            data.activities[index] = activity
        } else {
            data.activities.append(activity)
        }
        save()
        showToast(t("Activity saved"))
    }

    func deleteActivity(_ id: String) {
        data.activities.removeAll { $0.id == id }
        save()
        showToast(t("Activity deleted"))
    }

    // MARK: - Snapshots

    @discardableResult
    func captureSnapshot(period: String, note: String? = nil) -> Snapshot {
        let liabilities = LedgerMath.totalLiabilitiesOf(data.liabilities)
        var snapshot = LedgerMath.buildSnapshot(
            assets: data.assets,
            period: period,
            origin: .captured,
            liabilities: liabilities,
            note: note
        )
        if let existing = data.snapshots.first(where: { $0.period == period }) {
            snapshot.id = existing.id
            snapshot.createdAt = existing.createdAt
        }
        data.snapshots.removeAll { $0.period == period }
        data.snapshots.append(snapshot)
        save()
        return snapshot
    }

    func saveManualSnapshot(
        period: String,
        groups: GroupTotals,
        liabilities: Int,
        note: String?
    ) {
        var snapshot = Snapshot(
            period: period,
            groups: groups,
            liabilities: liabilities,
            total: groups.total - liabilities,
            origin: .manual,
            note: note
        )
        if let existing = data.snapshots.first(where: { $0.period == period }) {
            snapshot.id = existing.id
            snapshot.createdAt = existing.createdAt
        }
        data.snapshots.removeAll { $0.period == period }
        data.snapshots.append(snapshot)
        save()
    }

    func updateManualSnapshot(_ snapshot: Snapshot) {
        data.snapshots.removeAll { $0.id == snapshot.id || $0.period == snapshot.period }
        data.snapshots.append(snapshot)
        save()
    }

    func deleteSnapshot(_ id: String) {
        data.snapshots.removeAll { $0.id == id }
        save()
        showToast(t("Snapshot deleted"))
    }

    // MARK: - Prices

    func refreshPrices() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let service = QuoteService()
        let active = data.assets.filter { !$0.archived && $0.priceKind != nil }
        let stockAssets = active.filter { $0.priceKind == .stock && !($0.symbol ?? "").isEmpty }
        let goldAssets = active.filter { $0.priceKind == .gold }
        guard !stockAssets.isEmpty || !goldAssets.isEmpty else {
            showToast(t("No live price sources found."))
            return
        }

        var failures: [String] = []
        var stockQuotes: [String: Quote] = [:]
        var goldQuotes: [String: Quote] = [:]
        var fetchedQuotes: [Quote] = []

        for asset in stockAssets {
            let symbol = asset.symbol?.uppercased() ?? ""
            do {
                let quote = try await service.fetchStock(symbol: symbol)
                stockQuotes[symbol] = quote
                fetchedQuotes.append(quote)
            } catch {
                failures.append(symbol)
            }
        }

        if !goldAssets.isEmpty {
            do {
                for quote in try await service.fetchGold() {
                    goldQuotes[quote.symbol] = quote
                    fetchedQuotes.append(quote)
                }
            } catch {
                failures.append(t("Gold"))
            }
        }

        let now = ISO8601DateFormatter().string(from: Date())
        for index in data.assets.indices {
            let asset = data.assets[index]
            guard !asset.archived, let quantity = asset.quantity, quantity > 0 else { continue }
            if asset.priceKind == .stock,
               let symbol = asset.symbol?.uppercased(),
               let quote = stockQuotes[symbol],
               let value = Money.safeInt(quantity * Double(quote.market)) {
                data.assets[index].unitPrice = quote.market
                data.assets[index].value = value
                data.assets[index].updatedAt = now
            } else if asset.priceKind == .gold {
                let code = GoldCatalog.productCode(asset.symbol)
                if let quote = goldQuotes[code] {
                    let buy = GoldCatalog.pricePerUnit(quote, basis: .buyBack, unit: asset.unit)
                    let sell = GoldCatalog.pricePerUnit(quote, basis: .market, unit: asset.unit)
                    let basis = data.settings.goldBasis == .buyBack ? buy : sell
                    if let value = Money.safeInt(quantity * Double(basis)) {
                        data.assets[index].shopBuyPrice = buy
                        data.assets[index].shopSellPrice = sell
                        data.assets[index].unitPrice = basis
                        data.assets[index].value = value
                        data.assets[index].updatedAt = now
                    }
                }
            }
        }

        var byID: [String: Quote] = [:]
        for quote in data.quotes { byID[quote.id] = quote }
        for quote in fetchedQuotes { byID[quote.id] = quote }
        data.quotes = byID.values.sorted { $0.id < $1.id }
        save()

        if failures.isEmpty {
            showToast(t("Prices updated"))
        } else {
            showToast(String(format: t("Could not update prices for %@."), failures.joined(separator: ", ")), error: true)
        }
    }

    /// Stores freshly fetched quotes without touching asset values. Used by the
    /// read-only gold price board so it can fall back to the last prices offline.
    func cacheQuotes(_ fresh: [Quote]) {
        guard !fresh.isEmpty else { return }
        var byID: [String: Quote] = [:]
        for quote in data.quotes { byID[quote.id] = quote }
        for quote in fresh { byID[quote.id] = quote }
        data.quotes = byID.values.sorted { $0.id < $1.id }
        save()
    }

    // MARK: - Backup

    func backupData() throws -> Data {
        let raw = try BackupCodec.export(data)
        data.settings.lastBackupAt = ISO8601DateFormatter().string(from: Date())
        save()
        return raw
    }

    func importBackup(from url: URL) throws {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        let raw = try Data(contentsOf: url)
        let imported = try BackupCodec.importBackup(raw, currentSettings: data.settings)
        suppressSyncObservation = true
        data = imported
        save()
        suppressSyncObservation = false
        syncManager.resetAfterRestore(imported)
        showToast(t("Data restored"))
    }

    func eraseAllData() {
        let previous = data
        var settings = data.settings
        settings.onboardingComplete = true
        settings.lastRestoreAt = nil
        suppressSyncObservation = true
        data = LedgerData(settings: settings)
        save()
        suppressSyncObservation = false
        syncManager.resetAfterEraseAll(previous: previous)
    }
}

extension AppStore: CloudSyncHost {}
