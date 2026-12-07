import SwiftUI
import UniformTypeIdentifiers

// MARK: - Formatting helpers

enum ToolFormat {
    static func money(_ value: Double, _ language: AppLanguage) -> String {
        Money.format(Int(value.rounded()), language)
    }

    static func money(_ value: Double, _ language: AppLanguage, compact: Bool) -> String {
        Money.format(Int(value.rounded()), language, compact: compact)
    }

    static func signedMoney(_ value: Double, _ language: AppLanguage) -> String {
        Money.format(Int(value.rounded()), language, signed: true)
    }

    static func plainMoney(_ value: Double, _ language: AppLanguage) -> String {
        Money.format(Int(value.rounded()), language, currency: false)
    }

    /// Accepts a whole percentage, e.g. `7` renders as `7%`.
    static func percent(_ percentValue: Double, _ language: AppLanguage, digits: Int = 1) -> String {
        guard percentValue.isFinite else { return "0%" }
        return Money.number(percentValue, language, fractionDigits: digits) + "%"
    }

    static func signedPercent(_ percentValue: Double, _ language: AppLanguage, digits: Int = 1) -> String {
        guard percentValue.isFinite else { return "0%" }
        let sign = percentValue > 0 ? "+" : ""
        return sign + Money.number(percentValue, language, fractionDigits: digits) + "%"
    }

    static func shares(_ value: Double, _ language: AppLanguage) -> String {
        Money.number(value, language, fractionDigits: 0)
    }
}

// MARK: - Building blocks

struct ToolTileView: View {
    let label: String
    let value: String
    var sub: String?
    var tone: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.muted(scheme))
                .lineLimit(2)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tone ?? AppTheme.ink(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let sub {
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.surface2(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ToolDeltaText: View {
    let value: Double
    let language: AppLanguage
    var percent = false
    var size: CGFloat = 13

    private var formatted: String {
        percent
            ? ToolFormat.signedPercent(value, language)
            : ToolFormat.signedMoney(value, language)
    }

    var body: some View {
        Text(formatted)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(value > 0 ? AppTheme.up : value < 0 ? AppTheme.down : AppTheme.muted(.light))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

struct ToolNumberField: View {
    let label: String
    @Binding var value: Double
    var hint: String?
    var suffix: String?
    var fractionDigits: ClosedRange<Int> = 0...4
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.muted(scheme))
            HStack(spacing: 8) {
                TextField(label, value: $value, format: .number.locale(Locale(identifier: "vi_VN")).precision(.fractionLength(fractionDigits)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .rounded))
                    .monospacedDigit()
                if let suffix {
                    Text(suffix)
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AppTheme.surface2(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            if let hint {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
            }
        }
    }
}

struct ToolInlineNumberField: View {
    let placeholder: String
    @Binding var value: Double
    var suffix: String?
    var fractionDigits: ClosedRange<Int> = 0...2
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 4) {
            TextField(placeholder, value: $value, format: .number.locale(Locale(identifier: "vi_VN")).precision(.fractionLength(fractionDigits)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.system(.subheadline, design: .rounded))
                .monospacedDigit()
            if let suffix {
                Text(suffix)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppTheme.surface2(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct ToolSliderRow: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let display: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.muted(scheme))
                Spacer()
                Text(display)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.ink(scheme))
            }
            Slider(value: $value, in: range, step: step)
                .tint(AppTheme.accent)
        }
    }
}

struct ToolCard<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: title, subtitle: subtitle)
                content
            }
        }
    }
}

struct ToolChips: View {
    let items: [(String, String)]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.0)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.muted(scheme))
                    Text(item.1)
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.ink(scheme))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.surface2(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ToolTableView<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content
                .padding(.vertical, 2)
                .padding(.trailing, 4)
        }
    }
}

struct ToolHeaderCell: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(AppTheme.muted(scheme))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

struct ToolBodyCell: View {
    let text: String
    var strong = false
    var tone: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(strong ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(tone ?? AppTheme.ink(scheme))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

struct ToolNote: View {
    let text: String
    var tone: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(tone ?? AppTheme.muted(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ToolSubhead: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.ink(scheme))
            .padding(.top, 4)
    }
}

struct ToolErrorText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(AppTheme.down)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A JSON or CSV document for `fileExporter`.
struct ToolsFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .plainText] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
