import Testing
@testable import AssetLedgerCore

@Suite("Formatting and periods")
struct FormattingAndPeriodTests {
    @Test func moneyFormatting() {
        #expect(Money.format(100_000_000, .vi) == "₫100.000.000")
        #expect(Money.format(100_000_000, .en) == "₫100,000,000")
        #expect(Money.format(-2_500_000, .vi) == "−₫2.500.000")
        #expect(Money.format(1_422_250_000, .vi, compact: true) == "₫1,4 tỷ")
        #expect(Money.format(1_422_250_000, .en, compact: true) == "₫1.4B")
        #expect(Money.format(950_000_000, .vi, compact: true) == "₫950 triệu")
    }

    @Test func moneyParsing() {
        #expect(Money.parse("1.234.567") == 1_234_567)
        #expect(Money.parse("1,234,567") == 1_234_567)
        #expect(Money.parse("1,5 tr") == 1_500_000)
        #expect(Money.parse("2 tỷ") == 2_000_000_000)
        #expect(Money.parse("₫ 25.000.000") == 25_000_000)
        #expect(Money.parse("abc") == nil)
        #expect(Money.parseQuantity("12,5") == 12.5)
    }

    @Test func hugeValuesDoNotTrap() {
        #expect(Money.format(Int.max, .vi).hasPrefix("₫"))
        #expect(Money.formatDouble(1e30, .vi).hasPrefix("₫"))
        #expect(Money.formatDouble(-1e30, .vi, signed: true).hasPrefix("−₫"))
        #expect(Money.formatDouble(.infinity, .vi) == "—")
        #expect(Money.formatDouble(.nan, .vi) == "—")
        #expect(Money.number(.nan, .vi) == "—")
        #expect(Money.safeInt(1e30) == nil)
        #expect(Money.safeInt(.nan) == nil)
        #expect(Money.safeInt(1_000_000_000) == 1_000_000_000)
        #expect(Money.parse("999999999999999999999999999") == nil)
    }

    @Test func quarterPeriods() {
        #expect(Periods.periodOfDate("2025-02-14") == "2025-Q1")
        #expect(Periods.periodEnd("2024-Q2") == "2024-06-30")
        #expect(Periods.periodEnd("2025-Q4") == "2025-12-31")
        #expect(Periods.periodLabel("2025-Q3", .vi) == "Quý 3/2025")
        #expect(Periods.periodLabel("2025-Q3", .en) == "Q3 2025")
        #expect(Periods.recentPeriods(end: "2025-Q1", count: 3) == ["2025-Q1", "2024-Q4", "2024-Q3"])
    }

    @Test func isoDateRoundTrip() throws {
        let date = try #require(DateText.parseISO("2026-11-30"))
        #expect(DateText.iso(date) == "2026-11-30")
        #expect(Periods.snapshotEndDate("2026-Q4") == "2026-12-31")
    }

    @Test func dmyDateDisplay() throws {
        let date = try #require(DateText.parseISO("2026-12-05"))
        #expect(DateText.dmy(date) == "05-12-2026")
    }

    @Test func numberInputFormatting() {
        #expect(NumberInputFormatter.groupedInteger("1000") == "1.000")
        #expect(NumberInputFormatter.groupedInteger("000") == "0")
        #expect(NumberInputFormatter.groupedInteger("") == "")
        #expect(NumberInputFormatter.groupedInteger("10.000,95") == "10.000")
        #expect(NumberInputFormatter.groupedDecimal("10000,95", maxFractionDigits: 2) == "10.000,95")
        #expect(NumberInputFormatter.groupedDecimal("1.", maxFractionDigits: 2) == "1,")
        #expect(NumberInputFormatter.groupedDecimal("-1000,5", maxFractionDigits: 2) == "-1.000,5")
        #expect(NumberInputFormatter.formatDecimal(10000.95, maxFractionDigits: 2) == "10.000,95")
        #expect(NumberInputFormatter.parseDecimal("10.000,95") == 10000.95)
    }
}
