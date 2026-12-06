import SwiftUI

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case assets
    case activity
    case reports
    case tools
    case settings

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .overview: return "Overview"
        case .assets: return "Assets"
        case .activity: return "Activity"
        case .reports: return "Reports"
        case .tools: return "Tools"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .overview: return "house.fill"
        case .assets: return "wallet.pass.fill"
        case .activity: return "waveform.path.ecg"
        case .reports: return "chart.bar.fill"
        case .tools: return "wrench.and.screwdriver.fill"
        case .settings: return "slider.horizontal.3"
        }
    }

    /// Compact iPhone tab bar stays within the five-tab limit; Settings is
    /// reachable from the Overview toolbar.
    static var compactCases: [AppSection] {
        [.overview, .assets, .activity, .reports, .tools]
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var scheme
    @State private var selection: AppSection = .reports
    @State private var showFirstAsset = false

    var body: some View {
        Group {
            if !store.data.settings.onboardingComplete {
                WelcomeView(showFirstAsset: $showFirstAsset)
            } else if sizeClass == .regular {
                regularLayout
            } else {
                compactLayout
            }
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .preferredColorScheme(store.data.settings.themeMode.colorScheme)
        .task {
            store.startSync()
        }
        .sheet(isPresented: $showFirstAsset) {
            AssetEditorView(asset: nil) { asset in
                store.upsertAsset(asset)
                store.completeOnboarding()
                showFirstAsset = false
            }
        }        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastBanner(toast: toast)
                    .padding(.bottom, sizeClass == .compact && store.data.settings.onboardingComplete ? 78 : 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: store.toast)
        .onChange(of: store.toast) { _, newValue in
            guard let newValue else { return }
            Task {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                if store.toast?.id == newValue.id {
                    store.toast = nil
                }
            }
        }
    }

    private var compactLayout: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.compactCases) { section in
                NavigationStack {
                    screen(section)
                }
                .tabItem {
                    Label(store.t(section.titleKey), systemImage: section.icon)
                }
                .tag(section)
            }
        }
        .tint(AppTheme.accentStrong(scheme))
    }

    private var regularLayout: some View {
        NavigationSplitView {
            List {
                Section {
                    ForEach(AppSection.allCases) { section in
                        Button {
                            selection = section
                        } label: {
                            HStack(spacing: 10) {
                                Label(store.t(section.titleKey), systemImage: section.icon)
                                    .foregroundStyle(selection == section ? AppTheme.accentStrong(scheme) : AppTheme.ink(scheme))
                                Spacer()
                                if selection == section {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(AppTheme.accentStrong(scheme))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Asset Ledger")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 210, ideal: 240)
            .background(AppTheme.background(scheme))
        } detail: {
            NavigationStack {
                screen(selection)
            }
        }
        .tint(AppTheme.accentStrong(scheme))
    }

    @ViewBuilder
    private func screen(_ section: AppSection) -> some View {
        switch section {
        case .overview:
            OverviewView(selection: $selection)
        case .assets:
            AssetsView()
        case .activity:
            ActivityView()
        case .reports:
            ReportsView()
        case .tools:
            ToolsView()
        case .settings:
            SettingsView()
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @Binding var showFirstAsset: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    BrandMark(showsName: false)
                    Spacer()
                    Menu {
                        ForEach(AppLanguage.allCases) { language in
                            Button(language.label) { store.setLanguage(language) }
                        }
                    } label: {
                        Label(store.language.label, systemImage: "globe")
                            .font(.subheadline.weight(.medium))
                    }
                }
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Asset Ledger")
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(AppTheme.ink(scheme))
                    Text(store.t("Offline-first net-worth tracker for iPhone and iPad."))
                        .font(.title3)
                        .foregroundStyle(AppTheme.muted(scheme))
                    Text(store.t("Local data stays on this device."))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.accentStrong(scheme))
                }

                VStack(spacing: 12) {
                    ForEach(WelcomeFeature.all, id: \.title) { feature in
                        HStack(spacing: 12) {
                            Image(systemName: feature.icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(AppTheme.accentStrong(scheme))
                                .frame(width: 42, height: 42)
                                .background(AppTheme.accentSoft(scheme))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Text(store.t(feature.title))
                                .font(.headline)
                                .foregroundStyle(AppTheme.ink(scheme))
                            Spacer()
                        }
                        .padding(14)
                        .background(AppTheme.surface(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppTheme.line(scheme)))
                    }
                }

                VStack(spacing: 10) {
                    Button {
                        showFirstAsset = true
                    } label: {
                        Label(store.t("Add my first asset"), systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .foregroundStyle(.white)
                            .background(AppTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.completeOnboarding()
                    } label: {
                        Text(store.t("Explore overview"))
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .foregroundStyle(AppTheme.accentStrong(scheme))
                            .background(AppTheme.accentSoft(scheme), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)

                Text(store.t("Version") + " 1.0")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
    }
}

struct BrandMark: View {
    var showsName = true

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x0F6B4F), Color(hex: 0x16A374)], startPoint: .topLeading, endPoint: .bottomTrailing))
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach([8.0, 14.0, 20.0], id: \.self) { height in
                        Capsule()
                            .fill(.white.opacity(0.94))
                            .frame(width: 3.5, height: height)
                    }
                }
            }
            .frame(width: 42, height: 42)
            if showsName {
                Text("Asset Ledger")
                    .font(.system(size: 18, weight: .bold))
            }
        }
    }
}

private struct WelcomeFeature {
    let icon: String
    let title: String

    static let all: [WelcomeFeature] = [
        WelcomeFeature(icon: "wallet.pass.fill", title: "Assets"),
        WelcomeFeature(icon: "chart.bar.fill", title: "Reports"),
        WelcomeFeature(icon: "lock.shield.fill", title: "Local only"),
    ]
}
