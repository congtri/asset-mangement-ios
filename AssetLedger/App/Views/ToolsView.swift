import SwiftUI

struct ToolsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @State private var showSettings = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                toolLink(
                    icon: "slider.horizontal.3",
                    title: store.t("Pre-earnings simulator"),
                    subtitle: store.t("Size a trim before earnings, model price moves, and reconcile the plan with actual prices.")
                ) {
                    PreEarningsView()
                }

                toolLink(
                    icon: "chart.line.uptrend.xyaxis",
                    title: store.t("Stock trade journal"),
                    subtitle: store.t("Log stock fills, compare execution with your plan, and track realized P&L.")
                ) {
                    TradeJournalView()
                }

                toolLink(
                    icon: "chart.pie.fill",
                    title: store.t("Portfolio allocation and price simulation"),
                    subtitle: store.t("Analyze stock concentration by ticker and sector, and simulate price changes.")
                ) {
                    PortfolioRiskView()
                }

                toolLink(
                    icon: "seal.fill",
                    title: store.t("Gold prices"),
                    subtitle: store.t("Buy and sell prices for gold bars and rings, converted by weight.")
                ) {
                    GoldPricesView()
                }

                ToolNote(text: store.t("The toolkit runs entirely on this device. Nothing is uploaded and the inputs stay on this device."))
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t("Tools"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(store.t("Settings"))
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(store.t("Done")) { showSettings = false }
                        }
                    }
            }
        }
    }

    private func toolLink<Destination: View>(
        icon: String,
        title: String,
        subtitle: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            AppCard(padding: 16) {
                HStack(spacing: 14) {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(AppTheme.accentStrong(scheme))
                        .frame(width: 46, height: 46)
                        .background(AppTheme.accentSoft(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(AppTheme.ink(scheme))
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Text(store.t("Open tool"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accentStrong(scheme))
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            }
        }
        .buttonStyle(.plain)
    }
}
