import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum BalanceSheetPDF {
    static func render(data: LedgerData, language: AppLanguage, generatedAt: Date = Date()) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: L10n.text("Balance sheet", language),
            kCGPDFContextAuthor as String: "Asset Ledger",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        return renderer.pdfData { context in
            BalanceSheetPDFBuilder(
                context: context,
                data: data,
                language: language,
                pageRect: pageRect,
                generatedAt: generatedAt
            ).render()
        }
    }
}

struct PDFExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private final class BalanceSheetPDFBuilder {
    private let context: UIGraphicsPDFRendererContext
    private let data: LedgerData
    private let language: AppLanguage
    private let pageRect: CGRect
    private let generatedAt: Date
    private let previousQuarterSnapshot: Snapshot?
    private let yearAgoSnapshot: Snapshot?

    private let margin: CGFloat = 40
    private let contentWidth: CGFloat
    private var y: CGFloat = 40
    private var pageNumber = 0

    private let ink = UIColor(red: 0x14 / 255, green: 0x20 / 255, blue: 0x1A / 255, alpha: 1)
    private let muted = UIColor(red: 0x66 / 255, green: 0x73 / 255, blue: 0x6B / 255, alpha: 1)
    private let lightMuted = UIColor(red: 0x8C / 255, green: 0x98 / 255, blue: 0x91 / 255, alpha: 1)
    private let line = UIColor(red: 0xE3 / 255, green: 0xE8 / 255, blue: 0xE2 / 255, alpha: 1)
    private let accent = UIColor(red: 0x0F / 255, green: 0x6B / 255, blue: 0x4F / 255, alpha: 1)
    private let down = UIColor(red: 0xD6 / 255, green: 0x45 / 255, blue: 0x45 / 255, alpha: 1)
    private let surface = UIColor(red: 0xF0 / 255, green: 0xF3 / 255, blue: 0xEF / 255, alpha: 1)

    init(
        context: UIGraphicsPDFRendererContext,
        data: LedgerData,
        language: AppLanguage,
        pageRect: CGRect,
        generatedAt: Date
    ) {
        self.context = context
        self.data = data
        self.language = language
        self.pageRect = pageRect
        self.generatedAt = generatedAt
        self.contentWidth = pageRect.width - margin * 2

        let currentPeriod = Periods.currentPeriod(generatedAt)
        let previousPeriod = Periods.previousPeriod(currentPeriod)
        let yearAgoPeriod: String? = {
            guard let parts = Periods.quarterAndYear(currentPeriod) else { return nil }
            return Periods.periodFromParts(year: parts.year - 1, quarter: parts.quarter)
        }()
        self.previousQuarterSnapshot = Self.latestSnapshot(in: data, period: previousPeriod)
        self.yearAgoSnapshot = Self.latestSnapshot(in: data, period: yearAgoPeriod)
    }

    private static func latestSnapshot(in data: LedgerData, period: String?) -> Snapshot? {
        guard let period else { return nil }
        return data.snapshots
            .filter { $0.period == period }
            .max { $0.createdAt < $1.createdAt }
    }

    func render() {
        beginPage(first: true)
        drawDocumentHeader()
        drawSummary()
        drawAllocation()
        drawAssets()
        drawLiabilities()
        drawComparisonNote()
        drawFooter()
    }

    // MARK: - Pages

    private func beginPage(first: Bool) {
        context.beginPage()
        pageNumber += 1
        y = margin
        if !first {
            drawRunningHeader()
        }
    }

    private func ensureSpace(_ height: CGFloat) {
        if y + height > pageRect.height - 62 {
            drawFooter()
            beginPage(first: false)
        }
    }

    private func drawRunningHeader() {
        drawText(
            L10n.text("Balance sheet", language),
            font: .systemFont(ofSize: 9, weight: .medium),
            color: muted,
            rect: CGRect(x: margin, y: y, width: contentWidth, height: 14)
        )
        y += 24
    }

    private func drawFooter() {
        let footerY = pageRect.height - 38
        drawLine(from: CGPoint(x: margin, y: footerY - 10), to: CGPoint(x: pageRect.width - margin, y: footerY - 10))
        let generated = L10n.text("Generated on", language) + " " + DateText.dmy(generatedAt)
        drawText(
            generated,
            font: .systemFont(ofSize: 8.5),
            color: muted,
            rect: CGRect(x: margin, y: footerY, width: contentWidth * 0.7, height: 12)
        )
        drawText(
            "\(L10n.text("Page", language)) \(pageNumber)",
            font: .systemFont(ofSize: 8.5),
            color: muted,
            rect: CGRect(x: pageRect.width - margin - 80, y: footerY, width: 80, height: 12),
            alignment: .right
        )
    }

    // MARK: - Header and summary

    private func drawDocumentHeader() {
        drawText(
            "ASSET LEDGER",
            font: .systemFont(ofSize: 10, weight: .semibold),
            color: accent,
            rect: CGRect(x: margin, y: y, width: contentWidth, height: 14)
        )
        y += 22
        drawText(
            L10n.text("Balance sheet", language),
            font: .systemFont(ofSize: 26, weight: .bold),
            color: ink,
            rect: CGRect(x: margin, y: y, width: contentWidth, height: 34)
        )
        y += 38
        drawText(
            DateText.display(DateText.iso(generatedAt), language),
            font: .systemFont(ofSize: 10),
            color: muted,
            rect: CGRect(x: margin, y: y, width: contentWidth, height: 14)
        )
        y += 26
        drawLine(from: CGPoint(x: margin, y: y), to: CGPoint(x: pageRect.width - margin, y: y))
        y += 18
    }

    private func drawSummary() {
        let active = data.assets.filter { !$0.archived }
        let totalAssets = active.reduce(0) { $0 + $1.value }
        let totalLiabilities = data.liabilities.reduce(0) { $0 + $1.amount }
        let netWorth = totalAssets - totalLiabilities

        let boxes: [(String, Int, UIColor, String)] = [
            (
                L10n.text("Total assets", language),
                totalAssets,
                ink,
                comparisonLine(
                    current: totalAssets,
                    qoq: previousQuarterSnapshot?.groups.total,
                    yoy: yearAgoSnapshot?.groups.total
                )
            ),
            (
                L10n.text("Total liabilities", language),
                totalLiabilities,
                down,
                comparisonLine(
                    current: totalLiabilities,
                    qoq: previousQuarterSnapshot?.liabilities,
                    yoy: yearAgoSnapshot?.liabilities
                )
            ),
            (
                L10n.text("Net worth", language),
                netWorth,
                netWorth >= 0 ? accent : down,
                comparisonLine(
                    current: netWorth,
                    qoq: previousQuarterSnapshot.map { LedgerMath.snapshotTotal($0) },
                    yoy: yearAgoSnapshot.map { LedgerMath.snapshotTotal($0) }
                )
            ),
        ]

        let gap: CGFloat = 10
        let boxWidth = (contentWidth - gap * 2) / 3
        let boxHeight: CGFloat = 82

        for (index, box) in boxes.enumerated() {
            let rect = CGRect(
                x: margin + CGFloat(index) * (boxWidth + gap),
                y: y,
                width: boxWidth,
                height: boxHeight
            )
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 8)
            surface.setFill()
            path.fill()
            drawText(
                box.0,
                font: .systemFont(ofSize: 8.5, weight: .medium),
                color: muted,
                rect: CGRect(x: rect.minX + 10, y: rect.minY + 10, width: rect.width - 20, height: 12)
            )
            drawText(
                Money.format(box.1, language),
                font: .monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                color: box.2,
                rect: CGRect(x: rect.minX + 10, y: rect.minY + 28, width: rect.width - 20, height: 22)
            )
            drawText(
                box.3,
                font: .systemFont(ofSize: 7.2, weight: .regular),
                color: lightMuted,
                rect: CGRect(x: rect.minX + 10, y: rect.minY + 55, width: rect.width - 20, height: 12)
            )
        }
        y += boxHeight + 22
    }

    // MARK: - Allocation chart

    private func drawAllocation() {
        ensureSpace(210)
        drawSectionTitle(L10n.text("Allocation", language))

        let active = data.assets.filter { !$0.archived }
        let groups = AssetGroup.allCases.compactMap { group -> (AssetGroup, Int)? in
            let total = active
                .filter { $0.group == group }
                .reduce(0) { $0 + $1.value }
            return total > 0 ? (group, total) : nil
        }
        let total = groups.reduce(0) { $0 + $1.1 }
        guard total > 0 else {
            drawEmpty(L10n.text("No data", language))
            return
        }

        let chartSize: CGFloat = 150
        let center = CGPoint(x: margin + chartSize / 2, y: y + chartSize / 2)
        let radius = chartSize / 2 - 16
        let ringWidth: CGFloat = 24
        var start = -CGFloat.pi / 2

        for (group, value) in groups {
            let end = start + CGFloat(value) / CGFloat(total) * 2 * .pi
            let path = UIBezierPath(
                arcCenter: center,
                radius: radius,
                startAngle: start,
                endAngle: end,
                clockwise: true
            )
            path.lineWidth = ringWidth
            color(for: group).setStroke()
            path.stroke()
            start = end
        }

        drawText(
            L10n.text("Total assets", language),
            font: .systemFont(ofSize: 8, weight: .medium),
            color: muted,
            rect: CGRect(x: center.x - 70, y: center.y - 12, width: 140, height: 12),
            alignment: .center
        )
        drawText(
            Money.format(total, language, compact: true),
            font: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            color: ink,
            rect: CGRect(x: center.x - 70, y: center.y + 2, width: 140, height: 16),
            alignment: .center
        )

        let legendX = margin + chartSize + 26
        let legendWidth = pageRect.width - margin - legendX
        var legendY = y + 6
        for (group, value) in groups {
            let dot = UIBezierPath(ovalIn: CGRect(x: legendX, y: legendY + 2, width: 8, height: 8))
            color(for: group).setFill()
            dot.fill()
            drawText(
                group.label(language),
                font: .systemFont(ofSize: 9),
                color: ink,
                rect: CGRect(x: legendX + 14, y: legendY, width: legendWidth - 78, height: 14)
            )
            drawText(
                Money.percent(Double(value) / Double(total), language),
                font: .monospacedDigitSystemFont(ofSize: 9, weight: .medium),
                color: muted,
                rect: CGRect(x: pageRect.width - margin - 64, y: legendY, width: 64, height: 14),
                alignment: .right
            )
            legendY += 18
        }

        y += chartSize + 18
    }

    private func drawComparisonNote() {
        ensureSpace(30)
        drawText(
            L10n.text("QoQ/YoY compare with the previous quarter and the same quarter last year. '-' means no comparable snapshot.", language),
            font: .systemFont(ofSize: 7.5),
            color: lightMuted,
            rect: CGRect(x: margin, y: y, width: contentWidth, height: 22)
        )
        y += 18
    }

    // MARK: - Comparison helpers

    private func comparisonLine(current: Int, qoq: Int?, yoy: Int?) -> String {
        "QoQ \(percentChange(current: current, base: qoq)) · YoY \(percentChange(current: current, base: yoy))"
    }

    private func percentChange(current: Int, base: Int?) -> String {
        guard let base, base != 0 else { return "-" }
        let value = Double(current - base) / Double(base) * 100
        let sign = value > 0 ? "+" : ""
        return sign + Money.number(value, language, fractionDigits: 1) + "%"
    }

    private func color(for group: AssetGroup) -> UIColor {
        let hex = group.colorHex
        return UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    // MARK: - Assets

    private func drawAssets() {
        let active = data.assets.filter { !$0.archived }
        let totalAssets = active.reduce(0) { $0 + $1.value }

        drawSectionTitle(L10n.text("Assets", language))
        guard !active.isEmpty else {
            drawEmpty(L10n.text("No data", language))
            return
        }

        for group in AssetGroup.allCases {
            let items = active
                .filter { $0.group == group }
                .sorted { $0.value > $1.value }
            guard !items.isEmpty else { continue }

            ensureSpace(48)
            let groupTotal = items.reduce(0) { $0 + $1.value }
            let share = totalAssets > 0 ? Double(groupTotal) / Double(totalAssets) : 0
            drawText(
                group.label(language),
                font: .systemFont(ofSize: 11, weight: .semibold),
                color: ink,
                rect: CGRect(x: margin, y: y, width: contentWidth * 0.55, height: 16)
            )
            drawText(
                "\(Money.format(groupTotal, language))  ·  \(Money.percent(share, language))",
                font: .monospacedDigitSystemFont(ofSize: 9, weight: .medium),
                color: muted,
                rect: CGRect(x: margin + contentWidth * 0.5, y: y, width: contentWidth * 0.5, height: 16),
                alignment: .right
            )
            y += 20
            drawText(
                comparisonLine(
                    current: groupTotal,
                    qoq: previousQuarterSnapshot?.groups[group],
                    yoy: yearAgoSnapshot?.groups[group]
                ),
                font: .systemFont(ofSize: 8),
                color: lightMuted,
                rect: CGRect(x: margin + 4, y: y, width: contentWidth - 8, height: 12)
            )
            y += 15
            drawLine(from: CGPoint(x: margin, y: y), to: CGPoint(x: pageRect.width - margin, y: y), width: 0.5)
            y += 5

            for asset in items {
                ensureSpace(21)
                drawText(
                    asset.name,
                    font: .systemFont(ofSize: 10),
                    color: ink,
                    rect: CGRect(x: margin + 4, y: y, width: contentWidth - 140, height: 16)
                )
                drawText(
                    Money.format(asset.value, language),
                    font: .monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                    color: ink,
                    rect: CGRect(x: pageRect.width - margin - 132, y: y, width: 132, height: 16),
                    alignment: .right
                )
                y += 18
            }
            y += 8
        }
    }

    // MARK: - Liabilities

    private func drawLiabilities() {
        drawSectionTitle(L10n.text("Liabilities", language))
        let liabilities = data.liabilities.sorted { $0.amount > $1.amount }
        guard !liabilities.isEmpty else {
            drawEmpty(L10n.text("No liabilities yet", language))
            return
        }

        for liability in liabilities {
            ensureSpace(21)
            drawText(
                "\(liability.name)  ·  \(liability.term.label(language))",
                font: .systemFont(ofSize: 10),
                color: ink,
                rect: CGRect(x: margin + 4, y: y, width: contentWidth - 140, height: 16)
            )
            drawText(
                Money.format(liability.amount, language),
                font: .monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                color: down,
                rect: CGRect(x: pageRect.width - margin - 132, y: y, width: 132, height: 16),
                alignment: .right
            )
            y += 18
        }

        ensureSpace(42)
        y += 4
        drawLine(from: CGPoint(x: margin, y: y), to: CGPoint(x: pageRect.width - margin, y: y))
        y += 6
        let total = liabilities.reduce(0) { $0 + $1.amount }
        drawText(
            L10n.text("Total liabilities", language),
            font: .systemFont(ofSize: 11, weight: .semibold),
            color: ink,
            rect: CGRect(x: margin + 4, y: y, width: contentWidth - 140, height: 18)
        )
        drawText(
            Money.format(total, language),
            font: .monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            color: down,
            rect: CGRect(x: pageRect.width - margin - 132, y: y, width: 132, height: 18),
            alignment: .right
        )
        y += 20
        drawText(
            comparisonLine(
                current: total,
                qoq: previousQuarterSnapshot?.liabilities,
                yoy: yearAgoSnapshot?.liabilities
            ),
            font: .systemFont(ofSize: 8),
            color: lightMuted,
            rect: CGRect(x: margin + 4, y: y, width: contentWidth - 8, height: 12)
        )
        y += 18
    }

    // MARK: - Drawing helpers

    private func drawSectionTitle(_ title: String) {
        ensureSpace(34)
        drawText(
            title,
            font: .systemFont(ofSize: 15, weight: .bold),
            color: ink,
            rect: CGRect(x: margin, y: y, width: contentWidth, height: 20)
        )
        y += 24
    }

    private func drawEmpty(_ text: String) {
        drawText(
            text,
            font: .systemFont(ofSize: 10),
            color: muted,
            rect: CGRect(x: margin + 4, y: y, width: contentWidth, height: 16)
        )
        y += 24
    }

    private func drawText(
        _ text: String,
        font: UIFont,
        color: UIColor,
        rect: CGRect,
        alignment: NSTextAlignment = .left
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }

    private func drawLine(from start: CGPoint, to end: CGPoint, width: CGFloat = 1) {
        let path = UIBezierPath()
        path.move(to: start)
        path.addLine(to: end)
        path.lineWidth = width
        line.setStroke()
        path.stroke()
    }
}
