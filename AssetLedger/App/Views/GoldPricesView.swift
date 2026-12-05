import SwiftUI

struct GoldPricesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var unit: GoldUnit = .tael
    @State private var quotesByCode: [String: Quote] = [:]
    @State private var isLoading = false
    @State private var loadError: String?

    private enum GoldUnit: String, CaseIterable, Identifiable {
        case tael
        case chi
        case gram

        var id: String { rawValue }

        var unitString: String {
            switch self {
            case .tael: return "lượng"
            case .chi: return "chỉ"
            case .gram: return "gram"
            }
        }

        func label(_ language: AppLanguage) -> String {
            switch self {
            case .tael: return L10n.text("tael", language)
            case .chi: return L10n.text("chỉ", language)
            case .gram: return L10n.text("gram", language)
            }
        }
    }

    private var latestQuote: Quote? {
        quotesByCode.values.max { $0.fetchedAt < $1.fetchedAt }
    }

    private var groups: [(id: String, title: String, products: [GoldProduct])] {
        [
            ("bar", store.t("Gold bars"), GoldCatalog.products.filter { $0.category == "bar" }),
            ("ring", store.t("Gold rings"), GoldCatalog.products.filter { $0.category == "ring" }),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard

                if isLoading && quotesByCode.isEmpty {
                    AppCard {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(store.t("Loading gold prices…"))
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.muted(scheme))
                            Spacer()
                        }
                    }
                } else {
                    ForEach(groups, id: \.id) { group in
                        priceCard(title: group.title, products: group.products)
                    }
                }

                ToolNote(text: store.t("Reference prices from vang.today."))
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await refresh() }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t("Gold prices"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await refresh() }
                } label: {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(isLoading)
                .accessibilityLabel(store.t("Refresh prices"))
            }
        }
        .task {
            seedCachedQuotes()
            await refresh()
        }
    }

    private var headerCard: some View {
        ToolCard(
            title: store.t("Unit"),
            subtitle: store.t("Buy and sell prices for gold bars and rings, converted by weight.")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $unit) {
                    ForEach(GoldUnit.allCases) { item in
                        Text(item.label(store.language)).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption2)
                    Text("\(store.t("Unit")): \(unit.label(store.language))")
                    Spacer()
                    if let latestQuote {
                        Text("\(store.t("Updated at")) \(DateText.dateTime(latestQuote.fetchedAt, store.language))")
                    } else {
                        Text(store.t("Never"))
                    }
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.muted(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

                if let loadError {
                    ToolErrorText(text: loadError)
                }
            }
        }
    }

    private func priceCard(title: String, products: [GoldProduct]) -> some View {
        let available = products.filter { quotesByCode[$0.code] != nil }
        return ToolCard(title: title) {
            if available.isEmpty {
                ToolNote(text: store.t("No gold quotes available."))
            } else {
                VStack(spacing: 0) {
                    ForEach(available) { product in
                        if let quote = quotesByCode[product.code] {
                            priceRow(product, quote)
                            if product.id != available.last?.id {
                                Divider().padding(.leading, 2)
                            }
                        }
                    }
                }
            }
        }
    }

    private func priceRow(_ product: GoldProduct, _ quote: Quote) -> some View {
        let buy = GoldCatalog.pricePerUnit(quote, basis: .buyBack, unit: unit.unitString)
        let sell = GoldCatalog.pricePerUnit(quote, basis: .market, unit: unit.unitString)
        let spread = sell - buy
        let spreadPercent = buy > 0 ? Double(spread) / Double(buy) : 0

        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(product.label(store.language))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.ink(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(store.t("Spread")) \(ToolFormat.money(Double(spread), store.language)) (\(Money.percent(spreadPercent, store.language)))")
                    .font(.system(.caption2, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.muted(scheme))
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    Text(store.t("Buy"))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(AppTheme.muted(scheme))
                    MoneyText(
                        value: buy,
                        language: store.language,
                        size: 14,
                        weight: .semibold,
                        color: AppTheme.up
                    )
                }
                HStack(spacing: 6) {
                    Text(store.t("Sell"))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(AppTheme.muted(scheme))
                    MoneyText(
                        value: sell,
                        language: store.language,
                        size: 14,
                        weight: .semibold
                    )
                }
            }
            .layoutPriority(1)
        }
        .padding(.vertical, 9)
    }

    private func seedCachedQuotes() {
        guard quotesByCode.isEmpty else { return }
        let cached = store.data.quotes.filter { $0.kind == .gold }
        quotesByCode = Dictionary(uniqueKeysWithValues: cached.map { ($0.symbol, $0) })
    }

    @MainActor
    private func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await QuoteService().fetchGold()
            quotesByCode = Dictionary(uniqueKeysWithValues: fresh.map { ($0.symbol, $0) })
            store.cacheQuotes(fresh)
            loadError = nil
        } catch {
            loadError = quotesByCode.isEmpty
                ? store.t("Could not load gold prices.")
                : store.t("Using saved prices.")
        }
    }
}
