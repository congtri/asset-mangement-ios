import SwiftUI

struct AssetRow: View {
    let asset: Asset
    let language: AppLanguage
    let onEdit: () -> Void
    let onArchive: () -> Void
    let onDelete: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var meta: String {
        var pieces: [String] = [asset.group.label(language)]
        if let quantity = asset.quantity {
            let unit = asset.unit.map { " \($0)" } ?? ""
            pieces.append(Money.number(quantity, language, fractionDigits: 4) + unit)
        }
        if asset.archived {
            pieces.append(L10n.text("Archived", language))
        }
        return pieces.joined(separator: " · ")
    }

    @ViewBuilder
    private var nameSymbol: some View {
        HStack(spacing: 6) {
            Text(asset.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.ink(scheme))
                .lineLimit(1)
            if let symbol = asset.symbol, !symbol.isEmpty,
               symbol.caseInsensitiveCompare(asset.name) != .orderedSame {
                Text(symbol)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(AppTheme.muted(scheme))
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var gainView: some View {
        if let gain = asset.gainLoss {
            GainPill(gain: gain, language: language)
        }
    }

    private var menu: some View {
        Menu {
            Button {
                onEdit()
            } label: {
                Label(L10n.text("Edit", language), systemImage: "pencil")
            }
            Button {
                onArchive()
            } label: {
                Label(
                    L10n.text(asset.archived ? "Restore" : "Archive", language),
                    systemImage: asset.archived ? "arrow.uturn.backward" : "archivebox"
                )
            }
            Divider()
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label(L10n.text("Delete", language), systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(AppTheme.muted(scheme))
                .frame(width: 28)
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onEdit) {
                Group {
                    if sizeClass == .compact {
                        compactContent
                    } else {
                        regularContent
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            menu
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .opacity(asset.archived ? 0.55 : 1)
    }

    private var compactContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Color.clear
                    .frame(width: 14, height: 14)
                nameSymbol
                Spacer(minLength: 6)
                MoneyText(value: asset.value, language: language, size: 15, weight: .semibold)
                    .layoutPriority(1)
            }
            HStack(spacing: 6) {
                Text(meta)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
                    .lineLimit(1)
                Spacer(minLength: 4)
                gainView
            }
            .padding(.leading, 26)
        }
    }

    private var regularContent: some View {
        HStack(spacing: 12) {
            Color.clear
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 3) {
                nameSymbol
                Text(meta)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                MoneyText(value: asset.value, language: language, size: 15, weight: .semibold)
                gainView
            }
            .layoutPriority(1)
        }
    }
}

struct ActivityRow: View {
    let activity: Activity
    let language: AppLanguage
    let assetName: String?
    var onEdit: (() -> Void)?
    let onDelete: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var tone: Color {
        switch activity.type.sign {
        case 1: return AppTheme.up
        case -1: return AppTheme.down
        default: return AppTheme.muted(scheme)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                onEdit?()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: activity.type.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tone)
                        .frame(width: 36, height: 36)
                        .background(tone.opacity(0.12))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activity.type.label(language))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.ink(scheme))
                        HStack(spacing: 4) {
                            Text(DateText.short(activity.date, language))
                                .fixedSize(horizontal: true, vertical: false)
                            if let assetName {
                                Text("·")
                                Text(assetName)
                            } else if let note = activity.note, !note.isEmpty {
                                Text("·")
                                Text(note).lineLimit(1)
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(AppTheme.muted(scheme))
                        .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(
                        (activity.type.sign > 0 ? "+" : activity.type.sign < 0 ? "−" : "") +
                        Money.format(activity.amount, language)
                    )
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(tone)
                    .layoutPriority(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                if let onEdit {
                    Button(action: onEdit) {
                        Label(L10n.text("Edit", language), systemImage: "pencil")
                    }
                }
                Button(role: .destructive, action: onDelete) {
                    Label(L10n.text("Delete", language), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(AppTheme.muted(scheme))
                    .frame(width: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 14)
        .contextMenu {
            if let onEdit {
                Button(action: onEdit) {
                    Label(L10n.text("Edit", language), systemImage: "pencil")
                }
            }
            Button(role: .destructive, action: onDelete) {
                Label(L10n.text("Delete", language), systemImage: "trash")
            }
        }
    }
}
