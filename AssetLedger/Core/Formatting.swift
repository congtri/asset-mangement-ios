import Foundation

enum Money {
    private static func locale(for language: AppLanguage) -> Locale {
        Locale(identifier: language == .vi ? "vi_VN" : "en_US")
    }

    static func format(
        _ value: Int,
        _ language: AppLanguage,
        compact: Bool = false,
        signed: Bool = false,
        currency: Bool = true
    ) -> String {
        formatDouble(Double(value), language, compact: compact, signed: signed, currency: currency)
    }

    /// Formats a Double without converting it to Int, so very large or negative
    /// simulation values cannot trap. Non-finite values render as an em dash.
    static func formatDouble(
        _ value: Double,
        _ language: AppLanguage,
        compact: Bool = false,
        signed: Bool = false,
        currency: Bool = true
    ) -> String {
        guard value.isFinite else { return "—" }
        if compact {
            return compactFormat(value, language, signed: signed, currency: currency)
        }
        return plainDouble(value, language, signed: signed, currency: currency)
    }

    private static func plainDouble(
        _ value: Double,
        _ language: AppLanguage,
        signed: Bool,
        currency: Bool
    ) -> String {
        let rounded = value.rounded()
        let magnitude = abs(rounded)
        let formatter = NumberFormatter()
        formatter.locale = locale(for: language)
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        let digits = formatter.string(from: NSNumber(value: magnitude)) ?? "\(magnitude)"

        let sign: String
        if signed && rounded > 0 {
            sign = "+"
        } else if rounded < 0 {
            sign = "−"
        } else {
            sign = ""
        }
        guard currency else { return sign + digits }
        return "\(sign)₫\(digits)"
    }

    static func number(_ value: Double, _ language: AppLanguage, fractionDigits: Int = 0) -> String {
        guard value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.locale = locale(for: language)
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = fractionDigits
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func percent(_ fraction: Double, _ language: AppLanguage, digits: Int = 1) -> String {
        guard fraction.isFinite else { return "0%" }
        let value = fraction * 100
        return number(value, language, fractionDigits: digits) + "%"
    }

    private static func compactFormat(
        _ value: Double,
        _ language: AppLanguage,
        signed: Bool,
        currency: Bool
    ) -> String {
        let magnitude = abs(value)
        let units: [(Double, String)]
        if language == .vi {
            units = [(1_000_000_000_000, " nghìn tỷ"), (1_000_000_000, " tỷ"), (1_000_000, " triệu"), (1_000, " nghìn")]
        } else {
            units = [(1_000_000_000_000, "T"), (1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")]
        }

        for (threshold, suffix) in units where magnitude >= threshold {
            let scaled = value / threshold
            let text = number(scaled, language, fractionDigits: 1) + suffix
            let sign = signed && value > 0 ? "+" : ""
            return currency ? "\(sign)₫\(text)" : sign + text
        }

        return plainDouble(value, language, signed: signed, currency: currency)
    }

    /// Converts a Double to Int only when the rounded result is representable.
    static func safeInt(_ value: Double) -> Int? {
        guard value.isFinite else { return nil }
        let rounded = value.rounded()
        let upper = 9_223_372_036_854_775_808.0 // 2^63, exclusive upper bound
        guard rounded >= -upper, rounded < upper else { return nil }
        return Int(rounded)
    }

    /// Parses human-typed VND input such as `1.234.567`, `1,234,567`,
    /// `1,5 tr`, or `2 tỷ`.
    static func parse(_ raw: String) -> Int? {
        guard let value = parseNumber(raw) else { return nil }
        return safeInt(value)
    }

    static func parseQuantity(_ raw: String) -> Double? {
        guard let value = parseNumber(raw), value.isFinite else { return nil }
        return (value * 10_000).rounded() / 10_000
    }

    private static func parseNumber(_ raw: String) -> Double? {
        var input = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        input = input.replacingOccurrences(of: "\u{00A0}", with: " ")
        input = input.replacingOccurrences(of: "₫", with: "")
        input = input.replacingOccurrences(of: "đ", with: "")
        input = input.replacingOccurrences(of: "vnd", with: "")
        input = input.replacingOccurrences(of: "vnđ", with: "")
        input = input.replacingOccurrences(of: " ", with: "")
        guard !input.isEmpty, !input.hasPrefix("-") else { return nil }

        var multiplier: Double = 1
        let suffixes: [(String, Double)] = [
            ("nghìn", 1_000), ("nghin", 1_000), ("triệu", 1_000_000), ("trieu", 1_000_000),
            ("tỷ", 1_000_000_000), ("ty", 1_000_000_000), ("billion", 1_000_000_000),
            ("million", 1_000_000), ("tr", 1_000_000), ("k", 1_000), ("m", 1_000_000), ("b", 1_000_000_000),
        ]
        for (suffix, factor) in suffixes where input.hasSuffix(suffix) {
            multiplier = factor
            input.removeLast(suffix.count)
            break
        }
        if input.hasSuffix(".") || input.hasSuffix(",") {
            input.removeLast()
        }
        guard !input.isEmpty else { return nil }

        let allowed = CharacterSet(charactersIn: "0123456789.,")
        guard input.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        let separators = input.filter { $0 == "." || $0 == "," }
        var normalized: String

        if separators.isEmpty {
            normalized = input
        } else if Set(separators).count == 2 {
            guard let decimalIndex = input.lastIndex(where: { $0 == "." || $0 == "," }) else { return nil }
            let integerText = String(input[..<decimalIndex])
            let fractionText = String(input[input.index(after: decimalIndex)...])
            guard let integer = Int(integerText.filter { $0.isNumber }), !fractionText.contains(where: { !$0.isNumber }) else {
                return nil
            }
            normalized = fractionText.isEmpty ? "\(integer)" : "\(integer).\(fractionText)"
        } else {
            let separator = separators.first!
            let parts = input.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
            if parts.count > 2 {
                guard parts.allSatisfy({ $0.count == 3 || $0 == parts.first }), parts.first?.isEmpty == false else {
                    return nil
                }
                normalized = parts.joined()
            } else if parts.count == 2 {
                let head = parts[0]
                let tail = parts[1]
                guard !head.isEmpty, tail.allSatisfy(\.isNumber) else { return nil }
                normalized = tail.count == 3 ? head + tail : "\(head).\(tail)"
            } else {
                normalized = input
            }
        }

        guard normalized.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) != nil,
              let value = Double(normalized) else { return nil }
        return value * multiplier
    }
}

enum DateText {
    static func parseISO(_ value: String) -> Date? {
        let parts = value.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: components)
    }

    static func iso(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    /// Day-month-year display without a month name, e.g. `05-12-2026`.
    static func dmy(_ date: Date) -> String {
        let isoDate = iso(date)
        let parts = isoDate.split(separator: "-")
        guard parts.count == 3 else { return isoDate }
        return "\(parts[2])-\(parts[1])-\(parts[0])"
    }

    static func todayISO() -> String {
        iso(Date())
    }

    static func display(_ value: String, _ language: AppLanguage) -> String {
        guard let date = parseISO(value) else { return value }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static func short(_ value: String, _ language: AppLanguage) -> String {
        guard let date = parseISO(value) else { return value }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_GB")
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.string(from: date)
    }

    static func monthHeader(_ value: String, _ language: AppLanguage) -> String {
        guard let date = parseISO(value) else { return value }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = language == .vi ? "'Tháng' M, yyyy" : "MMMM yyyy"
        return formatter.string(from: date)
    }

    static func dateTime(_ isoString: String, _ language: AppLanguage) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: isoString) ?? ISO8601DateFormatter().date(from: isoString)
        guard let date else { return isoString }
        let display = DateFormatter()
        display.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        display.dateStyle = .medium
        display.timeStyle = .short
        return display.string(from: date)
    }
}
