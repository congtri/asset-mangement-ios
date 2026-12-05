import SwiftUI

struct PortfolioRiskView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var changeInput = "-20"

    private var summary: PortfolioRiskSummary {
        PortfolioRisk.summary(assets: store.data.assets, liabilities: store.data.liabilities)
    }

    private var priceChangePercent: Double? {
        let trimmed = changeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
        return value
    }

    private var validScenario: Bool {
        guard let value = priceChangePercent else { return false }
        return value >= -100 && value <= 100
    }

    private var stress: StressTestResult? {
        guard validScenario, let value = priceChangePercent else { return nil }
        return try? PortfolioRisk.stressTest(summary, priceChangePercent: value)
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
        .navigationTitle(store.t("Portfolio concentration"))
    }

    private var stressCard: some View {
        ToolCard(
            title: store.t("Stock price stress test"),
            subtitle: store.t("Only stock values change; other assets and liabilities stay the same.")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField(store.t("Stock price change"), text: $changeInput)
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.body, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(AppTheme.surface2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Text("%")
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted(scheme))
                }

                HStack(spacing: 8) {
                    ForEach([-10.0, -20, -30], id: \.self) { value in
                        Button {
                            changeInput = String(Int(value))
                        } label: {
                            Text("\(Int(value))%")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    priceChangePercent == value
                                        ? AppTheme.accentSoft(scheme)
                                        : AppTheme.surface2(scheme)
                                )
                                .foregroundStyle(
                                    priceChangePercent == value
                                        ? AppTheme.accentStrong(scheme)
                                        : AppTheme.muted(scheme)
                                )
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }

                if !validScenario {
                    ToolErrorText(text: store.t("Enter a percentage between -100 and +100."))
                } else {
                    ToolNote(text: store.t("Enter a percentage from -100% to +100%."))
                }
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
