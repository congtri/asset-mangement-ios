import Foundation

// MARK: - Configuration

enum CloudSyncConfig {
    /// Change `containerIdentifier` if the iCloud container created in Xcode
    /// differs. The feature is compiled in but stays disabled until the
    /// `CLOUDKIT_ENABLED` compilation condition and the iCloud entitlement are
    /// added; otherwise the app never creates a CKContainer.
    static let containerIdentifier = "iCloud.com.assetledger.ios"
    static let zoneName = "AssetLedgerZone"
    static let recordType = "LedgerDocument"
    static let recordName = "ledger"
    static let subscriptionID = "asset-ledger-zone-subscription"

    static var isEnabled: Bool {
        #if CLOUDKIT_ENABLED
        return true
        #else
        return false
        #endif
    }
}

extension Notification.Name {
    static let cloudSyncRemoteChange = Notification.Name("AssetLedgerCloudSyncRemoteChange")
}

// MARK: - Status

enum SyncStatus: Equatable, Sendable {
    case notConfigured
    case unavailable
    case signedOut
    case syncing
    case upToDate
    case failed

    var titleKey: String {
        switch self {
        case .notConfigured: return "Not configured"
        case .unavailable: return "iCloud unavailable"
        case .signedOut: return "Signed out of iCloud"
        case .syncing: return "Synchronizing…"
        case .upToDate: return "Up to date"
        case .failed: return "Sync failed"
        }
    }

    var detailKey: String {
        switch self {
        case .notConfigured:
            return "This build has not been configured for iCloud. See the README for the CloudKit setup steps."
        case .unavailable:
            return "iCloud is temporarily unavailable. Your data remains fully usable on this device."
        case .signedOut:
            return "Sign in to iCloud in the Settings app to sync across devices."
        case .syncing:
            return "Synchronizing changes…"
        case .upToDate:
            return "Your ledger is up to date across devices using this Apple Account."
        case .failed:
            return "Sync failed. Your data is safe on this device; try again when the connection improves."
        }
    }

    var systemImage: String {
        switch self {
        case .notConfigured: return "icloud.slash"
        case .unavailable: return "icloud.slash"
        case .signedOut: return "person.crop.circle.badge.exclamationmark"
        case .syncing: return "arrow.triangle.2.circlepath.icloud"
        case .upToDate: return "checkmark.icloud"
        case .failed: return "exclamationmark.icloud"
        }
    }
}

enum SyncAccountState: Equatable, Sendable {
    case available
    case noAccount
    case restricted
    case unavailable
}

enum SyncAccountGate {
    /// Returns the status that should stop a sync, or `nil` when the account is
    /// ready. Pure so the account-change behavior can be tested without CloudKit.
    static func blockingStatus(for account: SyncAccountState) -> SyncStatus? {
        switch account {
        case .available: return nil
        case .noAccount: return .signedOut
        case .restricted, .unavailable: return .unavailable
        }
    }
}

// MARK: - Keys and clock

enum SyncEntityKind: String, CaseIterable, Codable, Sendable {
    case asset
    case liability
    case activity
    case snapshot
    case tradeFill
}

enum SyncKey {
    static func make(_ kind: SyncEntityKind, _ id: String) -> String {
        "\(kind.rawValue):\(id)"
    }

    static func hasKind(_ key: String, _ kind: SyncEntityKind) -> Bool {
        key.hasPrefix("\(kind.rawValue):")
    }
}

enum SyncClock {
    static func now(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func revision(deviceId: String, at date: Date = Date()) -> String {
        "\(now(date))-\(deviceId)"
    }

    static func date(from value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    /// Compares timestamps as instants, not as strings (model timestamps omit
    /// fractional seconds while sync timestamps include them).
    static func compare(_ lhs: String, _ rhs: String) -> Int {
        if let left = date(from: lhs), let right = date(from: rhs) {
            if left < right { return -1 }
            if left > right { return 1 }
        }
        if lhs < rhs { return -1 }
        if lhs > rhs { return 1 }
        return 0
    }
}

// MARK: - Sync document

/// The CloudKit payload. Quotes and device preferences are deliberately not
/// synced: quotes are a cache and settings such as language/theme are per device.
struct SyncDocument: Codable, Equatable, Sendable {
    static let currentFormat = "asset-ledger-sync"
    static let currentVersion = 1

    var format: String
    var version: Int
    var revision: String
    var modifiedAt: String
    var deviceId: String
    var assets: [Asset]
    var liabilities: [Liability]
    var activities: [Activity]
    var snapshots: [Snapshot]
    var tradeFills: [StockTradeFill]
    var entityModifiedAt: [String: String]
    var tombstones: [String: String]

    enum CodingKeys: String, CodingKey {
        case format, version, revision, modifiedAt, deviceId
        case assets, liabilities, activities, snapshots, tradeFills
        case entityModifiedAt, tombstones
    }

    init(
        revision: String,
        modifiedAt: String,
        deviceId: String,
        assets: [Asset] = [],
        liabilities: [Liability] = [],
        activities: [Activity] = [],
        snapshots: [Snapshot] = [],
        tradeFills: [StockTradeFill] = [],
        entityModifiedAt: [String: String] = [:],
        tombstones: [String: String] = [:]
    ) {
        self.format = Self.currentFormat
        self.version = Self.currentVersion
        self.revision = revision
        self.modifiedAt = modifiedAt
        self.deviceId = deviceId
        self.assets = assets
        self.liabilities = liabilities
        self.activities = activities
        self.snapshots = snapshots
        self.tradeFills = tradeFills
        self.entityModifiedAt = entityModifiedAt
        self.tombstones = tombstones
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decodeIfPresent(String.self, forKey: .format) ?? Self.currentFormat
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        revision = try container.decodeIfPresent(String.self, forKey: .revision) ?? ""
        modifiedAt = try container.decodeIfPresent(String.self, forKey: .modifiedAt) ?? ""
        deviceId = try container.decodeIfPresent(String.self, forKey: .deviceId) ?? ""
        assets = try container.decodeIfPresent([Asset].self, forKey: .assets) ?? []
        liabilities = try container.decodeIfPresent([Liability].self, forKey: .liabilities) ?? []
        activities = try container.decodeIfPresent([Activity].self, forKey: .activities) ?? []
        snapshots = try container.decodeIfPresent([Snapshot].self, forKey: .snapshots) ?? []
        tradeFills = try container.decodeIfPresent([StockTradeFill].self, forKey: .tradeFills) ?? []
        entityModifiedAt = try container.decodeIfPresent([String: String].self, forKey: .entityModifiedAt) ?? [:]
        tombstones = try container.decodeIfPresent([String: String].self, forKey: .tombstones) ?? [:]
    }

    init(ledger: LedgerData, state: SyncTrackerState, revision: String, modifiedAt: String) {
        self.init(
            revision: revision,
            modifiedAt: modifiedAt,
            deviceId: state.deviceId,
            assets: Self.dedupe(ledger.assets).sorted { $0.id < $1.id },
            liabilities: Self.dedupe(ledger.liabilities).sorted { $0.id < $1.id },
            activities: Self.dedupe(ledger.activities).sorted { $0.id < $1.id },
            snapshots: Self.dedupe(ledger.snapshots).sorted { $0.id < $1.id },
            tradeFills: Self.dedupe(ledger.tradeFills).sorted { $0.id < $1.id },
            entityModifiedAt: state.entityModifiedAt,
            tombstones: state.tombstones
        )
    }

    func applying(to ledger: LedgerData) -> LedgerData {
        var next = ledger
        next.assets = assets
        next.liabilities = liabilities
        next.activities = activities
        next.snapshots = snapshots
        next.tradeFills = tradeFills
        return next
    }

    /// Order-insensitive comparison of the synced payload.
    func sameContent(as other: SyncDocument) -> Bool {
        Self.map(assets) == Self.map(other.assets)
            && Self.map(liabilities) == Self.map(other.liabilities)
            && Self.map(activities) == Self.map(other.activities)
            && Self.map(snapshots) == Self.map(other.snapshots)
            && Self.map(tradeFills) == Self.map(other.tradeFills)
            && entityModifiedAt == other.entityModifiedAt
            && tombstones == other.tombstones
    }

    private static func map<T: Identifiable>(_ values: [T]) -> [String: T] where T.ID == String {
        var result: [String: T] = [:]
        for value in values {
            result[value.id] = value
        }
        return result
    }

    private static func dedupe<T: Identifiable>(_ values: [T]) -> [T] where T.ID == String {
        var seen = Set<String>()
        return values.filter { seen.insert($0.id).inserted }
    }
}

// MARK: - Tracker state

struct SyncTrackerState: Codable, Equatable, Sendable {
    var deviceId: String
    var entityModifiedAt: [String: String]
    var tombstones: [String: String]
    var lastServerRevision: String?
    var lastSyncAt: String?
    var localDirty: Bool

    enum CodingKeys: String, CodingKey {
        case deviceId, entityModifiedAt, tombstones, lastServerRevision, lastSyncAt, localDirty
    }

    init(
        deviceId: String = UUID().uuidString.lowercased(),
        entityModifiedAt: [String: String] = [:],
        tombstones: [String: String] = [:],
        lastServerRevision: String? = nil,
        lastSyncAt: String? = nil,
        localDirty: Bool = true
    ) {
        self.deviceId = deviceId
        self.entityModifiedAt = entityModifiedAt
        self.tombstones = tombstones
        self.lastServerRevision = lastServerRevision
        self.lastSyncAt = lastSyncAt
        self.localDirty = localDirty
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceId = try container.decodeIfPresent(String.self, forKey: .deviceId)
            ?? UUID().uuidString.lowercased()
        entityModifiedAt = try container.decodeIfPresent([String: String].self, forKey: .entityModifiedAt) ?? [:]
        tombstones = try container.decodeIfPresent([String: String].self, forKey: .tombstones) ?? [:]
        lastServerRevision = try container.decodeIfPresent(String.self, forKey: .lastServerRevision)
        lastSyncAt = try container.decodeIfPresent(String.self, forKey: .lastSyncAt)
        localDirty = try container.decodeIfPresent(Bool.self, forKey: .localDirty) ?? true
    }
}

// MARK: - Transport

struct SyncRemoteEnvelope: Equatable, Sendable {
    var revision: String
    var changeTag: String?
    var modifiedAt: String
    var deviceId: String
    /// `nil` when the payload was not downloaded because the revision matched.
    var document: SyncDocument?
}

protocol SyncTransport: Sendable {
    func accountStatus() async throws -> SyncAccountState
    func fetch(knownRevision: String?) async throws -> SyncRemoteEnvelope?
    func upload(_ document: SyncDocument, expectedChangeTag: String?) async throws -> SyncRemoteEnvelope
}

enum SyncTransportError: LocalizedError, Equatable, Sendable {
    case conflict
    case notAuthenticated
    case unavailable
    case invalidData
    case network
    case retryExceeded
    case other(String)

    var errorDescription: String? {
        switch self {
        case .conflict: return "The iCloud record changed while saving."
        case .notAuthenticated: return "No iCloud account is available."
        case .unavailable: return "iCloud is temporarily unavailable."
        case .invalidData: return "The iCloud sync payload is invalid."
        case .network: return "The network is unavailable."
        case .retryExceeded: return "Too many concurrent iCloud changes; retry later."
        case .other(let message): return message
        }
    }
}

struct SyncOutcome: Sendable {
    var ledger: LedgerData
    var state: SyncTrackerState
    var downloaded: Bool
    var uploaded: Bool
}

// MARK: - State persistence

struct SyncStateStore: Sendable {
    var url: URL

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("AssetLedger", isDirectory: true)
            .appendingPathComponent("sync-state.json")
    }

    static var `default`: SyncStateStore {
        SyncStateStore(url: defaultURL)
    }

    func load() -> SyncTrackerState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SyncTrackerState.self, from: data)
    }

    func save(_ state: SyncTrackerState) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(state).write(to: url, options: .atomic)
    }
}
