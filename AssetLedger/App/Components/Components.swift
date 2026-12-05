import SwiftUI

struct MoneyText: View {
    let value: Int
    let language: AppLanguage
    var size: CGFloat = 17
    var weight: Font.Weight = .semibold
    var color: Color?
    var compact = false
    var signed = false
    var currency = true

    var body: some View {
        Text(Money.format(value, language, compact: compact, signed: signed, currency: currency))
            .font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .foregroundStyle(color ?? .primary)
    }
}

struct GroupDot: View {
    let group: AssetGroup
    var size: CGFloat = 9

    var body: some View {
        Circle()
            .fill(Color(hex: group.colorHex))
            .frame(width: size, height: size)
    }
}

struct GroupBadge: View {
    let group: AssetGroup
    let language: AppLanguage
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 6) {
            GroupDot(group: group, size: 8)
            Text(group.shortLabel(language))
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(AppTheme.muted(scheme))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(AppTheme.surface2(scheme))
        .clipShape(Capsule())
    }
}

struct GainPill: View {
    let gain: GainLoss
    let language: AppLanguage
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isUp = gain.delta >= 0
        HStack(spacing: 3) {
            Image(systemName: isUp ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 9, weight: .bold))
            Text(Money.format(gain.delta, language, signed: true))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
            Text("(\(Money.percent(gain.percent, language)))")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .opacity(0.8)
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(isUp ? AppTheme.up : AppTheme.down)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(isUp ? AppTheme.upSoft(scheme) : AppTheme.downSoft(scheme))
        .clipShape(Capsule())
    }
}

struct StatTile: View {
    let label: String
    let value: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.muted(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.ink(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.surface2(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        AppCard {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(AppTheme.accentStrong(scheme))
                    .frame(width: 70, height: 70)
                    .background(AppTheme.accentSoft(scheme))
                    .clipShape(Circle())
                Text(title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.ink(scheme))
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AppTheme.muted(scheme))
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.accent)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }
}

struct ToastBanner: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? Color.orange : Color.green)
            Text(toast.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
        .padding(.horizontal, 16)
    }
}

struct ValueRow: View {
    let label: String
    let value: String
    var strong = false
    var tone: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(strong ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(strong ? AppTheme.ink(scheme) : AppTheme.muted(scheme))
            Spacer()
            Text(value)
                .font(.system(size: strong ? 16 : 14, weight: strong ? .semibold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tone ?? AppTheme.ink(scheme))
        }
    }
}

struct SectionActionHeader: View {
    let title: String
    var subtitle: String?
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            CardTitle(title: title, subtitle: subtitle)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.accentStrong(scheme))
                    .buttonStyle(.plain)
            }
        }
    }
}
