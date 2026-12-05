import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum AppTheme {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0B120F) : Color(hex: 0xF5F7F3)
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x141C18) : Color(hex: 0xFFFFFF)
    }

    static func surface2(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1B2621) : Color(hex: 0xF0F3EF)
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xEEF4EF) : Color(hex: 0x14201A)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x93A39A) : Color(hex: 0x66736B)
    }

    static func line(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x26332C) : Color(hex: 0xE3E8E2)
    }

    static func accentStrong(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x82DFB9) : Color(hex: 0x0A523C)
    }

    static func accentSoft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x16352A) : Color(hex: 0xE1EFE7)
    }

    static let accent = Color(hex: 0x0F6B4F)
    static let up = Color(hex: 0x1F8A65)
    static let down = Color(hex: 0xD64545)

    static func upSoft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x123126) : Color(hex: 0xE6F4ED)
    }

    static func downSoft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x3A1B1B) : Color(hex: 0xFBEAEA)
    }
}

struct AppCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(AppTheme.line(scheme), lineWidth: 1)
            )
            .shadow(color: scheme == .dark ? .clear : Color.black.opacity(0.035), radius: 14, y: 6)
    }
}

struct CardTitle: View {
    let title: String
    var subtitle: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(AppTheme.ink(scheme))
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.muted(scheme))
            }
        }
    }
}

extension ThemeMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
