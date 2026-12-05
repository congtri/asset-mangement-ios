import Foundation
import Combine

enum PreEarningsStoreError: LocalizedError {
    case invalidBackup

    var errorDescription: String? {
        switch self {
        case .invalidBackup:
            return "The file is invalid or unsupported."
        }
    }
}

/// Persists the pre-earnings simulator state (inputs, saved plans, multi-holding
/// portfolio and results journal) in the same JSON shape as the web tool.
@MainActor
final class PreEarningsStore: ObservableObject {
    @Published var inputs = PreEarningsInputs()
    @Published var plans: [PreEarningsPlan] = []
    @Published var holdings: [PreEarningsHolding] = []
    @Published var journal: [PreEarningsJournalEntry] = []
    @Published var commonMove: Double = -7

    private let url: URL

    nonisolated static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("AssetLedger", isDirectory: true)
            .appendingPathComponent("pre-earnings.json")
    }

    init(url: URL = PreEarningsStore.defaultURL) {
        self.url = url
        load()
    }

    func save() {
        do {
            let backup = PreEarningsBackup(
                inputs: inputs,
                plans: plans,
                portfolio: holdings,
                portfolioMove: commonMove,
                journal: journal
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(backup)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
        } catch {
            // The tool remains usable even when the file cannot be written.
        }
    }

    func backupData() throws -> Data {
        let backup = PreEarningsBackup(
            inputs: inputs,
            plans: plans,
            portfolio: holdings,
            portfolioMove: commonMove,
            journal: journal
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(backup)
    }

    func restore(from fileURL: URL) throws {
        let didAccess = fileURL.startAccessingSecurityScopedResource()
        defer { if didAccess { fileURL.stopAccessingSecurityScopedResource() } }
        let raw = try Data(contentsOf: fileURL)
        let backup = try JSONDecoder().decode(PreEarningsBackup.self, from: raw)
        guard backup.v == 3 else { throw PreEarningsStoreError.invalidBackup }
        if let inputs = backup.inputs { self.inputs = inputs }
        if let plans = backup.plans { self.plans = Array(plans.prefix(6)) }
        if let portfolio = backup.portfolio { self.holdings = portfolio }
        if let move = backup.portfolioMove, move.isFinite { self.commonMove = move }
        if let journal = backup.journal { self.journal = journal }
        save()
    }

    func resetInputs() {
        inputs = PreEarningsInputs()
        save()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let raw = try Data(contentsOf: url)
            let backup = try JSONDecoder().decode(PreEarningsBackup.self, from: raw)
            if let inputs = backup.inputs { self.inputs = inputs }
            if let plans = backup.plans { self.plans = Array(plans.prefix(6)) }
            if let portfolio = backup.portfolio { self.holdings = portfolio }
            if let move = backup.portfolioMove, move.isFinite { self.commonMove = move }
            if let journal = backup.journal { self.journal = journal }
        } catch {
            // Keep defaults when the stored file is unreadable.
        }
    }
}
