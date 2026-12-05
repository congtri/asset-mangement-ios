import Foundation

// MARK: - Language

enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case vi
    case en

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vi: return "Tiếng Việt"
        case .en: return "English"
        }
    }

    static var systemDefault: AppLanguage {
        Locale.current.language.languageCode?.identifier == "vi" ? .vi : .en
    }
}

// MARK: - Asset groups

enum AssetGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case cash
    case savings
    case stocks
    case gold
    case realEstate
    case other

    var id: String { rawValue }

    var colorHex: UInt32 {
        switch self {
        case .cash: return 0x1F8A65
        case .savings: return 0x3F6FD1
        case .stocks: return 0x6F42C1
        case .gold: return 0xC9A227
        case .realEstate: return 0xE07A36
        case .other: return 0x58606D
        }
    }

    func label(_ language: AppLanguage) -> String {
        L10n.text("group.\(rawValue)", language)
    }

    func shortLabel(_ language: AppLanguage) -> String {
        L10n.text("group.short.\(rawValue)", language)
    }

    var tracksUnitsByDefault: Bool {
        self == .stocks || self == .gold
    }
}

// MARK: - Quotes

enum PriceKind: String, Codable, Sendable {
    case stock
    case gold
}

enum QuoteSource: String, Codable, Sendable {
    case dummy
    case vangToday = "vang.today"
    case dnse
}

struct Quote: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var kind: PriceKind
    var symbol: String
    var market: Int
    var buyBack: Int
    var currency: String = "VND"
    var fetchedAt: String
    var source: QuoteSource
}

// MARK: - Assets

struct Asset: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var group: AssetGroup
    var value: Int
    var quantity: Double?
    var unit: String?
    var unitPrice: Int?
    var buyPrice: Int?
    var buyTotal: Int?
    var shopBuyPrice: Int?
    var shopSellPrice: Int?
    var priceKind: PriceKind?
    var symbol: String?
    var sector: String?
    var note: String?
    var archived: Bool
    var createdAt: String
    var updatedAt: String

    init(
        id: String = UUID().uuidString.lowercased(),
        name: String,
        group: AssetGroup,
        value: Int,
        quantity: Double? = nil,
        unit: String? = nil,
        unitPrice: Int? = nil,
        buyPrice: Int? = nil,
        buyTotal: Int? = nil,
        shopBuyPrice: Int? = nil,
        shopSellPrice: Int? = nil,
        priceKind: PriceKind? = nil,
        symbol: String? = nil,
        sector: String? = nil,
        note: String? = nil,
        archived: Bool = false,
        createdAt: String = ISO8601DateFormatter().string(from: Date()),
        updatedAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.name = name
        self.group = group
        self.value = value
        self.quantity = quantity
        self.unit = unit
        self.unitPrice = unitPrice
        self.buyPrice = buyPrice
        self.buyTotal = buyTotal
        self.shopBuyPrice = shopBuyPrice
        self.shopSellPrice = shopSellPrice
        self.priceKind = priceKind
        self.symbol = symbol
        self.sector = sector
        self.note = note
        self.archived = archived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var realisableValue: Int? {
        guard priceKind == .gold,
              let quantity,
              let shopBuyPrice,
              quantity > 0,
              shopBuyPrice > 0 else { return nil }
        return Int((quantity * Double(shopBuyPrice)).rounded())
    }

    var gainLoss: GainLoss? {
        LedgerMath.gainLossOf(asset: self, currentValue: realisableValue)
    }
}

// MARK: - Stock trade fills

enum TradeSide: String, Codable, Sendable {
    case buy
    case sell

    func label(_ language: AppLanguage) -> String {
        L10n.text(self == .buy ? "Buy" : "Sell", language)
    }
}

struct StockTradeFill: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var assetId: String
    var symbol: String
    var date: String
    var side: TradeSide
    var quantity: Double
    var price: Int
    var grossAmount: Int
    var fees: Int
    var taxes: Int
    var plannedPrice: Int?
    var sector: String?
    var note: String?
    var positionQuantityAfter: Double
    var positionCostAfter: Int
    var costBasisRemoved: Int?
    var realizedPnl: Int?
    /// Cash asset updated by this fill, and the signed change applied.
    /// `nil` means the user chose not to update any asset.
    var cashAssetId: String?
    var cashDelta: Int?
    var createdAt: String

    init(
        id: String = UUID().uuidString.lowercased(),
        assetId: String,
        symbol: String,
        date: String,
        side: TradeSide,
        quantity: Double,
        price: Int,
        grossAmount: Int,
        fees: Int,
        taxes: Int,
        plannedPrice: Int? = nil,
        sector: String? = nil,
        note: String? = nil,
        positionQuantityAfter: Double,
        positionCostAfter: Int,
        costBasisRemoved: Int? = nil,
        realizedPnl: Int? = nil,
        cashAssetId: String? = nil,
        cashDelta: Int? = nil,
        createdAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.assetId = assetId
        self.symbol = symbol
        self.date = date
        self.side = side
        self.quantity = quantity
        self.price = price
        self.grossAmount = grossAmount
        self.fees = fees
        self.taxes = taxes
        self.plannedPrice = plannedPrice
        self.sector = sector
        self.note = note
        self.positionQuantityAfter = positionQuantityAfter
        self.positionCostAfter = positionCostAfter
        self.costBasisRemoved = costBasisRemoved
        self.realizedPnl = realizedPnl
        self.cashAssetId = cashAssetId
        self.cashDelta = cashDelta
        self.createdAt = createdAt
    }
}

// MARK: - Liabilities

enum LiabilityTerm: String, Codable, CaseIterable, Identifiable, Sendable {
    case shortTerm
    case longTerm

    var id: String { rawValue }

    func label(_ language: AppLanguage) -> String {
        L10n.text("liability.term.\(rawValue)", language)
    }
}

struct Liability: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var term: LiabilityTerm
    var amount: Int
    var note: String?
    var createdAt: String
    var updatedAt: String

    init(
        id: String = UUID().uuidString.lowercased(),
        name: String,
        term: LiabilityTerm,
        amount: Int,
        note: String? = nil,
        createdAt: String = ISO8601DateFormatter().string(from: Date()),
        updatedAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.name = name
        self.term = term
        self.amount = amount
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Activity

enum ActivityType: String, Codable, CaseIterable, Identifiable, Sendable {
    case income
    case expense
    case interestPaid
    case dividend
    case interestReceived
    case principalRepaid

    var id: String { rawValue }

    var sign: Int {
        switch self {
        case .income, .dividend, .interestReceived: return 1
        case .expense, .interestPaid: return -1
        case .principalRepaid: return 0
        }
    }

    var icon: String {
        switch self {
        case .income: return "arrow.down.circle.fill"
        case .expense: return "arrow.up.circle.fill"
        case .interestPaid: return "creditcard.fill"
        case .dividend: return "chart.line.uptrend.xyaxis"
        case .interestReceived: return "percent"
        case .principalRepaid: return "checkmark.circle.fill"
        }
    }

    func label(_ language: AppLanguage) -> String {
        L10n.text("activity.\(rawValue)", language)
    }
}

struct Activity: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var date: String
    var type: ActivityType
    var amount: Int
    var assetId: String?
    var note: String?
    var createdAt: String

    init(
        id: String = UUID().uuidString.lowercased(),
        date: String,
        type: ActivityType,
        amount: Int,
        assetId: String? = nil,
        note: String? = nil,
        createdAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.date = date
        self.type = type
        self.amount = amount
        self.assetId = assetId
        self.note = note
        self.createdAt = createdAt
    }
}

// MARK: - Snapshots

enum SnapshotOrigin: String, Codable, Sendable {
    case captured
    case manual
}

struct GroupTotals: Codable, Equatable, Hashable, Sendable {
    var values: [String: Int]

    init() {
        values = Dictionary(uniqueKeysWithValues: AssetGroup.allCases.map { ($0.rawValue, 0) })
    }

    init(_ pairs: [AssetGroup: Int]) {
        values = Dictionary(uniqueKeysWithValues: AssetGroup.allCases.map { ($0.rawValue, pairs[$0] ?? 0) })
    }

    subscript(group: AssetGroup) -> Int {
        get { values[group.rawValue] ?? 0 }
        set { values[group.rawValue] = newValue }
    }

    var total: Int {
        AssetGroup.allCases.reduce(0) { $0 + self[$1] }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        values = try container.decode([String: Int].self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}

struct Snapshot: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var period: String
    var groups: GroupTotals
    var liabilities: Int?
    var total: Int
    var origin: SnapshotOrigin
    var note: String?
    var createdAt: String

    init(
        id: String = UUID().uuidString.lowercased(),
        period: String,
        groups: GroupTotals,
        liabilities: Int? = nil,
        total: Int,
        origin: SnapshotOrigin,
        note: String? = nil,
        createdAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.period = period
        self.groups = groups
        self.liabilities = liabilities
        self.total = total
        self.origin = origin
        self.note = note
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, period, groups, liabilities, total, origin, note, createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        period = try container.decode(String.self, forKey: .period)
        groups = try container.decode(GroupTotals.self, forKey: .groups)
        liabilities = try container.decodeIfPresent(Int.self, forKey: .liabilities)
        total = try container.decode(Int.self, forKey: .total)
        let rawOrigin = try container.decodeIfPresent(String.self, forKey: .origin) ?? "manual"
        origin = SnapshotOrigin(rawValue: rawOrigin) ?? .manual
        note = try container.decodeIfPresent(String.self, forKey: .note)
        createdAt = try container.decode(String.self, forKey: .createdAt)
    }
}

// MARK: - Settings

enum GoldBasis: String, Codable, CaseIterable, Identifiable, Sendable {
    case buyBack
    case market

    var id: String { rawValue }

    func label(_ language: AppLanguage) -> String {
        L10n.text(self == .buyBack ? "settings.goldBasis.buyBack" : "settings.goldBasis.market", language)
    }
}

enum ThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    func label(_ language: AppLanguage) -> String {
        L10n.text("theme.\(rawValue)", language)
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    var goldBasis: GoldBasis = .buyBack
    var themeMode: ThemeMode = .system
    var language: AppLanguage = .systemDefault
    var onboardingComplete: Bool = false
    var lastBackupAt: String?
    var lastRestoreAt: String?

    enum CodingKeys: String, CodingKey {
        case goldBasis, themeMode, language, onboardingComplete, lastBackupAt, lastRestoreAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        goldBasis = try container.decodeIfPresent(GoldBasis.self, forKey: .goldBasis) ?? .buyBack
        themeMode = try container.decodeIfPresent(ThemeMode.self, forKey: .themeMode) ?? .system
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .systemDefault
        onboardingComplete = try container.decodeIfPresent(Bool.self, forKey: .onboardingComplete) ?? false
        lastBackupAt = try container.decodeIfPresent(String.self, forKey: .lastBackupAt)
        lastRestoreAt = try container.decodeIfPresent(String.self, forKey: .lastRestoreAt)
    }
}

// MARK: - Document

struct LedgerData: Codable, Equatable, Sendable {
    var assets: [Asset] = []
    var liabilities: [Liability] = []
    var activities: [Activity] = []
    var snapshots: [Snapshot] = []
    var quotes: [Quote] = []
    var tradeFills: [StockTradeFill] = []
    var settings: AppSettings = AppSettings()

    static let empty = LedgerData()
}

extension LedgerData {
    enum CodingKeys: String, CodingKey {
        case assets, liabilities, activities, snapshots, quotes, tradeFills, settings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assets = try container.decodeIfPresent([Asset].self, forKey: .assets) ?? []
        liabilities = try container.decodeIfPresent([Liability].self, forKey: .liabilities) ?? []
        activities = try container.decodeIfPresent([Activity].self, forKey: .activities) ?? []
        snapshots = try container.decodeIfPresent([Snapshot].self, forKey: .snapshots) ?? []
        quotes = try container.decodeIfPresent([Quote].self, forKey: .quotes) ?? []
        tradeFills = try container.decodeIfPresent([StockTradeFill].self, forKey: .tradeFills) ?? []
        settings = try container.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
    }
}
