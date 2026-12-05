import Foundation

enum Periods {
    private static let periodPattern = try! NSRegularExpression(pattern: #"^(\d{4})-Q([1-4])$"#)
    private static let isoPattern = try! NSRegularExpression(pattern: #"^(\d{4})-(\d{2})-(\d{2})$"#)

    static func isValidPeriod(_ period: String) -> Bool {
        periodPattern.firstMatch(in: period, range: NSRange(period.startIndex..., in: period)) != nil
    }

    static func isValidISODate(_ value: String) -> Bool {
        guard let date = DateText.parseISO(value) else { return false }
        return DateText.iso(date) == value
    }

    static func periodFromParts(year: Int, quarter: Int) -> String {
        precondition((1900...2200).contains(year))
        precondition((1...4).contains(quarter))
        return "\(year)-Q\(quarter)"
    }

    private static func parts(_ period: String) -> (year: Int, quarter: Int)? {
        guard let match = periodPattern.firstMatch(in: period, range: NSRange(period.startIndex..., in: period)),
              let yearRange = Range(match.range(at: 1), in: period),
              let quarterRange = Range(match.range(at: 2), in: period),
              let year = Int(period[yearRange]),
              let quarter = Int(period[quarterRange]) else { return nil }
        return (year, quarter)
    }

    static func periodOfDate(_ isoDate: String) -> String? {
        let pieces = isoDate.split(separator: "-")
        guard pieces.count == 3,
              let year = Int(pieces[0]),
              let month = Int(pieces[1]),
              (1...12).contains(month) else { return nil }
        return periodFromParts(year: year, quarter: (month - 1) / 3 + 1)
    }

    static func periodStart(_ period: String) -> String? {
        guard let parts = parts(period) else { return nil }
        return String(format: "%04d-%02d-01", parts.year, (parts.quarter - 1) * 3 + 1)
    }

    static func periodEnd(_ period: String) -> String? {
        guard let parts = parts(period) else { return nil }
        let month = parts.quarter * 3
        var components = DateComponents()
        components.year = parts.year
        components.month = month + 1
        components.day = 0
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let date = calendar.date(from: components) else { return nil }
        return DateText.iso(date)
    }

    static func snapshotEndDate(_ period: String) -> String {
        periodEnd(period) ?? period
    }

    static func snapshotLabel(_ period: String, _ language: AppLanguage) -> String {
        isValidPeriod(period) ? periodLabel(period, language) : DateText.display(period, language)
    }

    static func previousPeriod(_ period: String) -> String? {
        guard let parts = parts(period) else { return nil }
        return parts.quarter == 1
            ? periodFromParts(year: parts.year - 1, quarter: 4)
            : periodFromParts(year: parts.year, quarter: parts.quarter - 1)
    }

    static func periodLabel(_ period: String, _ language: AppLanguage) -> String {
        guard let parts = parts(period) else { return period }
        return language == .vi ? "Quý \(parts.quarter)/\(parts.year)" : "Q\(parts.quarter) \(parts.year)"
    }

    static func currentPeriod(_ date: Date = Date()) -> String {
        let components = Calendar.current.dateComponents([.year, .month], from: date)
        return periodFromParts(year: components.year ?? 2000, quarter: ((components.month ?? 1) - 1) / 3 + 1)
    }

    static func recentPeriods(end: String, count: Int) -> [String] {
        var result: [String] = []
        var cursor: String? = end
        for _ in 0..<count {
            guard let value = cursor else { break }
            result.append(value)
            cursor = previousPeriod(value)
        }
        return result
    }

    static func quarterAndYear(_ period: String) -> (year: Int, quarter: Int)? {
        parts(period)
    }
}
