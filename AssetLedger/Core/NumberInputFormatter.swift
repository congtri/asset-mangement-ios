import Foundation

enum NumberInputFormatter {
    /// Groups digits with dots: 1000 -> 1.000. A comma starts a fractional
    /// part, which is ignored because these fields store whole dong.
    static func groupedInteger(_ raw: String) -> String {
        let integerPart = raw.split(separator: ",", maxSplits: 1).first.map(String.init) ?? raw
        let digits = integerPart.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        let trimmed = String(digits.drop(while: { $0 == "0" }))
        return group(trimmed.isEmpty ? "0" : trimmed)
    }

    /// Groups the integer part with dots and keeps a decimal comma:
    /// 10000.95 -> 10.000,95. A trailing dot is treated as a typed decimal
    /// separator so users can type `1.` and continue with the fraction.
    static func groupedDecimal(_ raw: String, maxFractionDigits: Int) -> String {
        var text = raw
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        var negative = false
        if text.hasPrefix("-") {
            negative = true
            text.removeFirst()
        }

        var integerPart = text
        var fractionPart: String?
        if let comma = text.lastIndex(of: ",") {
            integerPart = String(text[..<comma])
            fractionPart = String(text[text.index(after: comma)...])
        } else if text.hasSuffix(".") {
            integerPart = String(text.dropLast())
            fractionPart = ""
        }

        let digits = integerPart.filter(\.isNumber)
        let trimmed = String(digits.drop(while: { $0 == "0" }))
        let grouped = group(trimmed.isEmpty ? "0" : trimmed)
        let sign = negative ? "-" : ""

        guard let fractionPart else { return sign + grouped }
        let fraction = String(fractionPart.filter(\.isNumber).prefix(Swift.max(0, maxFractionDigits)))
        return sign + grouped + "," + fraction
    }

    static func formatDecimal(_ value: Double, maxFractionDigits: Int) -> String {
        guard value.isFinite else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = "."
        formatter.decimalSeparator = ","
        formatter.maximumFractionDigits = Swift.max(0, maxFractionDigits)
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? ""
    }

    static func parseDecimal(_ text: String) -> Double? {
        let normalized = text
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        return Double(normalized)
    }

    private static func group(_ digits: String) -> String {
        let characters = Array(digits)
        var result = ""
        for (index, character) in characters.enumerated() {
            if index > 0, (characters.count - index) % 3 == 0 {
                result.append(".")
            }
            result.append(character)
        }
        return result
    }
}
