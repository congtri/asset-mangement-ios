import Foundation

enum BackupError: LocalizedError {
    case notABackup
    case unsupportedVersion
    case encrypted
    case invalid

    var errorDescription: String? {
        switch self {
        case .notABackup: return "This file is not an Asset Ledger backup."
        case .unsupportedVersion: return "Unsupported backup version."
        case .encrypted: return "Encrypted backups are not supported yet."
        case .invalid: return "The backup file is invalid."
        }
    }
}

private struct BackupPreferences: Codable {
    var goldBasis: GoldBasis?
    var themeMode: ThemeMode?
}

private struct BackupPayload: Codable {
    var assets: [Asset]
    var liabilities: [Liability]?
    var activities: [Activity]?
    var snapshots: [Snapshot]
    var quotes: [Quote]?
    var tradeFills: [StockTradeFill]?
    var preferences: BackupPreferences?
}

private struct BackupEnvelope: Codable {
    var format: String
    var version: Int
    var exportedAt: String
    var encrypted: Bool
    var data: BackupPayload
}

private struct EncryptedProbe: Decodable {
    var format: String?
    var encrypted: Bool?
}

enum BackupCodec {
    static let format = "asset-ledger-backup"
    static let version = 3

    static func export(_ data: LedgerData, at: Date = Date()) throws -> Data {
        let payload = BackupPayload(
            assets: data.assets,
            liabilities: data.liabilities,
            activities: data.activities,
            snapshots: data.snapshots,
            quotes: data.quotes,
            tradeFills: data.tradeFills,
            preferences: BackupPreferences(
                goldBasis: data.settings.goldBasis,
                themeMode: data.settings.themeMode
            )
        )
        let envelope = BackupEnvelope(
            format: format,
            version: version,
            exportedAt: ISO8601DateFormatter().string(from: at),
            encrypted: false,
            data: payload
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(envelope)
    }

    static func importBackup(
        _ raw: Data,
        currentSettings: AppSettings,
        at: Date = Date()
    ) throws -> LedgerData {
        let decoder = JSONDecoder()

        if let probe = try? decoder.decode(EncryptedProbe.self, from: raw) {
            guard probe.format == format else { throw BackupError.notABackup }
            if probe.encrypted == true { throw BackupError.encrypted }
        }

        let envelope: BackupEnvelope
        do {
            envelope = try decoder.decode(BackupEnvelope.self, from: raw)
        } catch {
            throw BackupError.invalid
        }

        guard envelope.format == format else { throw BackupError.notABackup }
        guard (1...version).contains(envelope.version) else { throw BackupError.unsupportedVersion }

        var settings = currentSettings
        settings.onboardingComplete = true
        settings.lastRestoreAt = ISO8601DateFormatter().string(from: at)
        if let preferences = envelope.data.preferences {
            if let basis = preferences.goldBasis { settings.goldBasis = basis }
            if let theme = preferences.themeMode { settings.themeMode = theme }
        }

        let normalizedSnapshots = envelope.data.snapshots.map { snapshot in
            var copy = snapshot
            copy.total = snapshot.groups.total - (snapshot.liabilities ?? 0)
            if copy.id.isEmpty { copy.id = UUID().uuidString.lowercased() }
            return copy
        }

        return LedgerData(
            assets: envelope.data.assets,
            liabilities: envelope.data.liabilities ?? [],
            activities: envelope.data.activities ?? [],
            snapshots: normalizedSnapshots,
            quotes: envelope.data.quotes ?? [],
            tradeFills: envelope.data.tradeFills ?? [],
            settings: settings
        )
    }

    static func exportFileName(at date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HHmmss"
        return "asset-backup-\(formatter.string(from: date)).json"
    }

    static func exportString(_ data: LedgerData, at: Date = Date()) throws -> String {
        String(decoding: try export(data, at: at), as: UTF8.self)
    }

    static func importBackup(
        _ json: String,
        currentSettings: AppSettings,
        at: Date = Date()
    ) throws -> LedgerData {
        try importBackup(Data(json.utf8), currentSettings: currentSettings, at: at)
    }
}

struct LedgerFileStore {
    var url: URL

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("AssetLedger", isDirectory: true)
            .appendingPathComponent("ledger.json")
    }

    static var `default`: LedgerFileStore {
        LedgerFileStore(url: defaultURL)
    }

    func load() throws -> LedgerData {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .empty
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        return try decoder.decode(LedgerData.self, from: data)
    }

    func save(_ data: LedgerData) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let raw = try encoder.encode(data)
        try raw.write(to: url, options: .atomic)
    }
}

extension LedgerData {
    static var demo: LedgerData {
        let now = ISO8601DateFormatter().string(from: Date())
        let assets: [Asset] = [
            Asset(name: "Tiền mặt", group: .cash, value: 25_000_000, note: "Chi tiêu hàng ngày"),
            Asset(name: "Tiết kiệm 6 tháng", group: .savings, value: 180_000_000),
            Asset(
                name: "PVT",
                group: .stocks,
                value: 725_800_000,
                quantity: 38_000,
                unit: "cổ phần",
                unitPrice: 19_100,
                buyPrice: 19_250,
                priceKind: .stock,
                symbol: "PVT",
                sector: "Vận tải"
            ),
            Asset(
                name: "Vàng DOJI",
                group: .gold,
                value: 103_600_000,
                quantity: 8,
                unit: "chỉ",
                unitPrice: 12_950_000,
                buyPrice: 15_616_250,
                buyTotal: 124_930_000,
                shopBuyPrice: 12_950_000,
                shopSellPrice: 13_450_000,
                priceKind: .gold,
                symbol: "DOJINHTV"
            ),
        ]
        var data = LedgerData(
            assets: assets,
            liabilities: [Liability(name: "Vay mua xe", term: .longTerm, amount: 120_000_000)],
            activities: [
                Activity(date: DateText.todayISO(), type: .income, amount: 45_000_000, note: "Lương tháng 12"),
                Activity(date: DateText.todayISO(), type: .expense, amount: 12_500_000, note: "Sinh hoạt"),
            ],
            snapshots: [],
            quotes: [],
            settings: AppSettings()
        )
        data.settings.onboardingComplete = true
        let period = Periods.currentPeriod()
        var snapshot = LedgerMath.buildSnapshot(
            assets: assets,
            period: period,
            origin: .captured,
            liabilities: 120_000_000
        )
        snapshot.createdAt = now
        data.snapshots = [snapshot]
        return data
    }
}
