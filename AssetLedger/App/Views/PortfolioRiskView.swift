import SwiftUI

struct PortfolioRiskView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var priceChange: Double = -20

    private var summary: PortfolioRiskSummary {
        PortfolioRisk.summary(assets: store.data.assets, liabilities: store.data.liabilities)
    }

    private var stress: StressTestResult? {
        try? PortfolioRisk.stressTest(summary, priceChangePercent: priceChange)
    }

    private var tone: Color {
        priceChange < 0 ? AppTheme.down : priceChange > 0 ? AppTheme.up : AppTheme.muted(scheme)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ToolTileView(
                        label: store.t("Stock value"),
                        value: ToolFormat.money(Double(summary.stockValue), store.language)
                    )
                    ToolTileView(
                        label: store.t("Stock share of net worth"),
                        value: summary.stockShareOfNetWorth.map { Money.percent($0, store.language) } ?? "—"
                    )
                    ToolTileView(
                        label: store.t("Scenario impact"),
                        value: stress.map { ToolFormat.signedMoney(Double($0.impact), store.language) } ?? "—",
                        tone: stress.map { $0.impact < 0 ? AppTheme.down : AppTheme.up }
                    )
                    ToolTileView(
                        label: store.t("Net worth after scenario"),
                        value: stress.map { ToolFormat.money(Double($0.projectedNetWorth), store.language) } ?? "—"
                    )
                }

                stressCard
                exposureCard(
                    title: store.t("Exposure by ticker"),
                    label: store.t("Ticker"),
                    entries: summary.tickers
                )
                exposureCard(
                    title: store.t("Exposure by sector"),
                    label: store.t("Sector"),
                    entries: summary.sectors
                )

                ToolNote(text: store.t("This is a scenario calculation, not a forecast or investment recommendation. It uses current asset values and does not model correlations or liquidity."))
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t("Portfolio allocation"))
    }

    private var stressCard: some View {
        ToolCard(
            title: store.t("Stock price simulation"),
            subtitle: store.t("Only stock values change; other assets and liabilities stay the same.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(ToolFormat.signedPercent(priceChange, store.language, digits: 0))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tone)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .contentTransition(.numericText())

                Slider(value: $priceChange, in: -100...100, step: 1)
                    .tint(tone)
                    .accessibilityLabel(store.t("Stock price change"))
                    .accessibilityValue(ToolFormat.signedPercent(priceChange, store.language, digits: 0))

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.t("Decrease"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.muted(scheme))
                        Text("-100%")
                            .font(.system(.caption2, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.muted(scheme))
                    }
                    Spacer()
                    Button {
                        priceChange = 0
                    } label: {
                        Text("0%")
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(AppTheme.surface2(scheme))
                            .foregroundStyle(AppTheme.ink(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(store.t("Increase"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.muted(scheme))
                        Text("+100%")
                            .font(.system(.caption2, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.muted(scheme))
                    }
                }

                ToolNote(text: store.t("Slide left to simulate a drop, right to simulate a rise. Results update as you drag."))
            }
        }
    }

    private func exposureCard(title: String, label: String, entries: [StockExposure]) -> some View {
        ToolCard(title: title, subtitle: store.t("Rows at 40% or more of stock value are highlighted.")) {
            if entries.isEmpty {
                ToolNote(text: store.t("No stock exposure to show."))
            } else {
                ToolNote(text: "\(label) · \(store.t("Stock value")) · \(store.t("Share of stocks")) · \(store.t("Share of net worth"))")
                    .padding(.bottom, 2)

                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.label == PortfolioRisk.unclassified ? store.t(entry.label) : entry.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.ink(scheme))
                                    .lineLimit(1)
                                if entry.shareOfStocks >= 0.4 {
                                    Text(store.t("High concentration"))
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(Color(hex: 0xA06A1F))
                                        .lineLimit(1)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color(hex: 0xA06A1F).opacity(0.12))
                                        .clipShape(Capsule())
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(ToolFormat.money(Double(entry.value), store.language))
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(AppTheme.ink(scheme))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Text("\(Money.percent(entry.shareOfStocks, store.language)) · \(entry.shareOfNetWorth.map { Money.percent($0, store.language) } ?? "—")")
                                    .font(.system(.caption2, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(AppTheme.muted(scheme))
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 8)

                        if entry.id != entries.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }
}
