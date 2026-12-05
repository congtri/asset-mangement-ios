import Foundation

struct StockExposure: Identifiable, Equatable, Sendable {
    var key: String
    var label: String
    var value: Int
    var shareOfStocks: Double
    var shareOfNetWorth: Double?

    var id: String { key }
}

struct PortfolioRiskSummary: Equatable, Sendable {
    var totalAssets: Int
    var totalLiabilities: Int
    var netWorth: Int
    var stockValue: Int
    var stockShareOfNetWorth: Double?
    var tickers: [StockExposure]
    var sectors: [StockExposure]
}

struct StressTestResult: Equatable, Sendable {
    var impact: Int
    var projectedStockValue: Int
    var projectedNetWorth: Int
}

enum StressTestError: Error, Equatable {
    case outOfRange
}

enum PortfolioRisk {
    static let unclassified = "Unclassified"
    static let unknown = "Unknown"

    private static func exposures(
        _ entries: [String: (label: String, value: Int)],
        stockValue: Int,
        netWorth: Int
    ) -> [StockExposure] {
        entries
            .map { key, entry in
                StockExposure(
                    key: key,
                    label: entry.label,
                    value: entry.value,
                    shareOfStocks: stockValue > 0 ? Double(entry.value) / Double(stockValue) : 0,
                    shareOfNetWorth: netWorth > 0 ? Double(entry.value) / Double(netWorth) : nil
                )
            }
            .sorted {
                $0.value != $1.value ? $0.value > $1.value : $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
            }
    }

    static func summary(assets: [Asset], liabilities: [Liability]) -> PortfolioRiskSummary {
        let activeAssets = assets.filter { !$0.archived }
        let totalAssets = activeAssets.reduce(0) { $0 + $1.value }
        let totalLiabilities = liabilities.reduce(0) { $0 + $1.amount }
        let netWorth = totalAssets - totalLiabilities
        let stocks = activeAssets.filter { $0.group == .stocks && $0.value > 0 }
        let stockValue = stocks.reduce(0) { $0 + $1.value }

        var tickerValues: [String: (label: String, value: Int, sectors: Set<String>)] = [:]
        var sectorValues: [String: (label: String, value: Int)] = [:]

        for asset in stocks {
            let symbol = asset.symbol?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
            let name = asset.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let ticker = symbol.isEmpty ? (name.isEmpty ? unknown : name) : symbol
            let sector = (asset.sector?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? unclassified

            var tickerEntry = tickerValues[ticker] ?? (label: ticker, value: 0, sectors: [])
            tickerEntry.value += asset.value
            tickerEntry.sectors.insert(sector)
            tickerValues[ticker] = tickerEntry

            var sectorEntry = sectorValues[sector] ?? (label: sector, value: 0)
            sectorEntry.value += asset.value
            sectorValues[sector] = sectorEntry
        }

        let tickers = tickerValues.mapValues { entry in
            (
                label: entry.sectors.count > 1
                    ? "\(entry.label) (\(entry.sectors.sorted().joined(separator: ", ")))"
                    : entry.label,
                value: entry.value
            )
        }

        return PortfolioRiskSummary(
            totalAssets: totalAssets,
            totalLiabilities: totalLiabilities,
            netWorth: netWorth,
            stockValue: stockValue,
            stockShareOfNetWorth: netWorth > 0 ? Double(stockValue) / Double(netWorth) : nil,
            tickers: exposures(tickers, stockValue: stockValue, netWorth: netWorth),
            sectors: exposures(sectorValues, stockValue: stockValue, netWorth: netWorth)
        )
    }

    static func stressTest(_ summary: PortfolioRiskSummary, priceChangePercent: Double) throws -> StressTestResult {
        guard priceChangePercent.isFinite, priceChangePercent >= -100, priceChangePercent <= 100 else {
            throw StressTestError.outOfRange
        }
        let impact = Int((Double(summary.stockValue) * priceChangePercent / 100).rounded())
        return StressTestResult(
            impact: impact,
            projectedStockValue: summary.stockValue + impact,
            projectedNetWorth: summary.netWorth + impact
        )
    }
}
