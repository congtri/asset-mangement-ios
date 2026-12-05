import Foundation

struct GoldProduct: Identifiable, Hashable, Sendable {
    var code: String
    var name: String
    var viName: String
    var category: String
    var aliases: [String]

    var id: String { code }

    func label(_ language: AppLanguage) -> String {
        language == .vi ? viName : name
    }
}

enum GoldCatalog {
    static let products: [GoldProduct] = [
        GoldProduct(code: "SJL1L10", name: "SJC gold bar", viName: "Vàng miếng SJC", category: "bar", aliases: ["SJC", "SJC9999", "SJCBAR", "VANGSJC", "MIENGSJC", "VANGMIENG"]),
        GoldProduct(code: "BTSJC", name: "Bao Tin gold bar", viName: "Vàng miếng Bảo Tín", category: "bar", aliases: ["BAOTIN", "BAOTINSJC"]),
        GoldProduct(code: "DOHNL", name: "DOJI Hanoi", viName: "Vàng DOJI Hà Nội", category: "bar", aliases: ["DOJIHN", "DOJIHANOI"]),
        GoldProduct(code: "DOHCML", name: "DOJI HCM", viName: "Vàng DOJI HCM", category: "bar", aliases: ["DOJIHCM"]),
        GoldProduct(code: "VNGSJC", name: "VN Gold bar", viName: "Vàng miếng VN Gold", category: "bar", aliases: ["VNGOLD"]),
        GoldProduct(code: "VIETTINMSJC", name: "Viettin gold bar", viName: "Vàng miếng Viettin", category: "bar", aliases: ["VIETTIN"]),
        GoldProduct(code: "PQHNVM", name: "PNJ Hanoi", viName: "Vàng PNJ Hà Nội", category: "bar", aliases: ["PNJ"]),
        GoldProduct(code: "SJ9999", name: "SJC ring", viName: "Vàng nhẫn SJC", category: "ring", aliases: ["SJCRING", "NHANSJC"]),
        GoldProduct(code: "DOJINHTV", name: "DOJI ring", viName: "Nhẫn DOJI", category: "ring", aliases: ["DOJI", "DOJIRING", "NHANDOJI", "DOJITRANGSUC", "NUTRANG"]),
        GoldProduct(code: "BT9999NTT", name: "Bao Tin 9999 ring", viName: "Nhẫn Bảo Tín 9999", category: "ring", aliases: ["BAOTIN9999", "BAOTINRING"]),
        GoldProduct(code: "PQHN24NTT", name: "PNJ 24K ring", viName: "Nhẫn PNJ 24K", category: "ring", aliases: ["PNJ24K", "PNJRING"]),
    ]

    static let defaultProduct = "SJL1L10"

    private static func compact(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return folded.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    static func productCode(_ symbol: String?) -> String {
        let value = compact(symbol ?? "")
        guard !value.isEmpty else { return defaultProduct }
        if let product = products.first(where: { $0.code == value || $0.aliases.contains(value) }) {
            return product.code
        }
        return value
    }

    static func product(_ symbol: String?) -> GoldProduct? {
        let code = productCode(symbol)
        return products.first { $0.code == code }
    }

    static func label(_ symbol: String?, _ language: AppLanguage) -> String {
        product(symbol)?.label(language) ?? productCode(symbol)
    }

    static func unitFactor(_ unit: String?) -> Double {
        switch compact(unit ?? "") {
        case "", "TAEL", "LUONG", "CAY": return 1
        case "CHI": return 0.1
        case "PHAN": return 0.01
        case "G", "GAM", "GRAM": return 1 / 37.5
        case "KG", "KILOGRAM": return 1000 / 37.5
        case "OZ", "OUNCE": return 1 / 1.205653
        default: return 1
        }
    }

    static func pricePerUnit(_ quote: Quote, basis: GoldBasis, unit: String?) -> Int {
        let perTael = basis == .buyBack ? quote.buyBack : quote.market
        return Int((Double(perTael) * unitFactor(unit)).rounded())
    }
}

enum QuoteError: LocalizedError {
    case network
    case invalid

    var errorDescription: String? {
        switch self {
        case .network: return "Network error"
        case .invalid: return "Invalid price data"
        }
    }
}

enum QuoteParser {
    /// Parses DNSE's OHLC chart response. DNSE quotes in thousands of VND, so
    /// the close is normalised to whole VND.
    static func dnseStock(from data: Data, symbol rawSymbol: String, fallbackDate: Date = Date()) throws -> Quote {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QuoteError.invalid
        }
        let closes = object["c"] as? [Any] ?? []
        let times = object["t"] as? [Any] ?? []
        guard let rawClose = closes.last, let close = number(rawClose), close > 0 else {
            throw QuoteError.invalid
        }
        let price = Int((close * 1000).rounded())
        guard price > 0 else { throw QuoteError.invalid }

        let normalized = rawSymbol.trimmingCharacters(in: .whitespaces).uppercased()
        let fetchedAt: String
        if let rawTime = times.last, let time = number(rawTime), time > 0 {
            let seconds = time > 1_000_000_000_000 ? time / 1000 : time
            fetchedAt = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: seconds))
        } else {
            fetchedAt = ISO8601DateFormatter().string(from: fallbackDate)
        }
        return Quote(
            id: "stock:\(normalized)",
            kind: .stock,
            symbol: normalized,
            market: price,
            buyBack: price,
            fetchedAt: fetchedAt,
            source: .dnse
        )
    }

    static func gold(from data: Data, at: Date = Date()) throws -> [Quote] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["success"] as? Bool == true,
              let prices = object["prices"] as? [String: Any] else { throw QuoteError.invalid }

        let fetchedAt: String
        if let timestamp = number(object["timestamp"]), timestamp > 0 {
            let seconds = timestamp > 1_000_000_000_000 ? timestamp / 1000 : timestamp
            fetchedAt = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: seconds))
        } else {
            fetchedAt = ISO8601DateFormatter().string(from: at)
        }

        var quotes: [Quote] = []
        for product in GoldCatalog.products {
            guard let raw = prices[product.code] as? [String: Any],
                  (raw["currency"] as? String) == "VND",
                  let buy = number(raw["buy"]),
                  let sell = number(raw["sell"]),
                  buy > 0, sell > 0 else { continue }
            quotes.append(
                Quote(
                    id: "gold:\(product.code)",
                    kind: .gold,
                    symbol: product.code,
                    market: Int(sell.rounded()),
                    buyBack: Int(buy.rounded()),
                    fetchedAt: fetchedAt,
                    source: .vangToday
                )
            )
        }
        guard !quotes.isEmpty else { throw QuoteError.invalid }
        return quotes
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }
}

extension QuoteParser {
    static func dnseStock(fromJSON json: String, symbol: String) throws -> Quote {
        try dnseStock(from: Data(json.utf8), symbol: symbol)
    }

    static func gold(fromJSON json: String) throws -> [Quote] {
        try gold(from: Data(json.utf8))
    }
}

struct QuoteService {
    var session: URLSession = .shared

    private static let dnseChartURL = "https://api.dnse.com.vn/chart-api/v2/ohlcs/stock"
    private static let lookbackSeconds = 7 * 24 * 60 * 60

    /// Fetches the latest close directly from DNSE. This removes the need for
    /// the old Cloudflare worker proxy; native apps are not affected by CORS.
    func fetchStock(symbol rawSymbol: String) async throws -> Quote {
        let symbol = rawSymbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard symbol.range(of: #"^[A-Z0-9]{2,10}$"#, options: .regularExpression) != nil else {
            throw QuoteError.invalid
        }

        let now = Int(Date().timeIntervalSince1970)
        guard var components = URLComponents(string: Self.dnseChartURL) else {
            throw QuoteError.invalid
        }
        components.queryItems = [
            URLQueryItem(name: "from", value: String(now - Self.lookbackSeconds)),
            URLQueryItem(name: "to", value: String(now)),
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "resolution", value: "1D"),
        ]
        guard let url = components.url else { throw QuoteError.invalid }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("asset-ledger/1.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 8

        var lastError: Error = QuoteError.network
        for attempt in 1...2 {
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw QuoteError.network }
                if !(200..<300).contains(http.statusCode) {
                    lastError = QuoteError.network
                    if (http.statusCode == 429 || http.statusCode >= 500), attempt < 2 {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        continue
                    }
                    throw lastError
                }
                return try QuoteParser.dnseStock(from: data, symbol: symbol)
            } catch {
                lastError = error
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            }
        }
        throw lastError
    }

    func fetchGold() async throws -> [Quote] {
        guard let url = URL(string: "https://www.vang.today/api/prices") else { throw QuoteError.invalid }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw QuoteError.network
        }
        return try QuoteParser.gold(from: data)
    }
}
