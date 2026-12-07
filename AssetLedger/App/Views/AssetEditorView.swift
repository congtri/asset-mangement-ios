import SwiftUI

struct AssetEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let asset: Asset?
    let onSave: (Asset) -> Void

    @State private var name: String
    @State private var group: AssetGroup
    @State private var valueText: String
    @State private var trackUnits: Bool
    @State private var quantityText: String
    @State private var unit: String
    @State private var unitPriceText: String
    @State private var buyPriceText: String
    @State private var buyTotalText: String
    @State private var symbol: String
    @State private var priceSymbol: String
    @State private var note: String
    @State private var goldCode: String
    @State private var shopBuyPrice: Int?
    @State private var shopSellPrice: Int?
    @State private var error: String?
    @State private var isFetching = false

    init(asset: Asset?, onSave: @escaping (Asset) -> Void) {
        self.asset = asset
        self.onSave = onSave
        _name = State(initialValue: asset?.name ?? "")
        _group = State(initialValue: asset?.group ?? .cash)
        _valueText = State(initialValue: asset.map { String($0.value) } ?? "")
        _trackUnits = State(initialValue: asset?.quantity != nil)
        _quantityText = State(initialValue: asset?.quantity.map { NumberInputFormatter.formatDecimal($0, maxFractionDigits: 4) } ?? "1")
        _unit = State(initialValue: asset?.unit ?? AssetEditorView.defaultUnit(asset?.group ?? .cash))
        _unitPriceText = State(initialValue: asset?.unitPrice.map { String($0) } ?? "")
        _buyPriceText = State(initialValue: asset?.buyPrice.map { String($0) } ?? "")
        _buyTotalText = State(initialValue: asset?.buyTotal.map { String($0) } ?? "")
        _symbol = State(initialValue: asset?.symbol ?? "")
        _priceSymbol = State(
            initialValue: asset?.priceKind == .stock ? (asset?.symbol ?? "").uppercased() : ""
        )
        _note = State(initialValue: asset?.note ?? "")
        _goldCode = State(initialValue: GoldCatalog.productCode(asset?.symbol))
        _shopBuyPrice = State(initialValue: asset?.shopBuyPrice)
        _shopSellPrice = State(initialValue: asset?.shopSellPrice)
    }

    private static func defaultUnit(_ group: AssetGroup) -> String {
        switch group {
        case .stocks: return "cổ phần"
        case .gold: return "chỉ"
        case .realEstate: return "m²"
        default: return ""
        }
    }

    private var quantity: Double? { Money.parseQuantity(quantityText) }
    private var unitPrice: Int? { Money.parse(unitPriceText) }
    private var typedValue: Int? { Money.parse(valueText) }

    private var currentValue: Int {
        if trackUnits, let quantity, let unitPrice,
           let value = Money.safeInt(quantity * Double(unitPrice)) {
            return value
        }
        return typedValue ?? 0
    }

    private var isStock: Bool { group == .stocks }
    private var isGold: Bool { group == .gold }
    private var tracksMarketPrice: Bool { isStock || isGold }

    private var displayedPrice: Int? {
        let trimmed = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard isStock, !trimmed.isEmpty, priceSymbol == trimmed else { return nil }
        return Money.parse(unitPriceText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(store.t("Name"), text: $name)
                    Picker(store.t("Group"), selection: $group) {
                        ForEach(AssetGroup.allCases) { item in
                            Label(item.label(store.language), systemImage: "circle.fill")
                                .tag(item)
                        }
                    }
                }

                Section {
                    Toggle(store.t("Track quantity and unit price"), isOn: $trackUnits)

                    if trackUnits {
                        HStack {
                            TextField(store.t("Quantity"), text: $quantityText.groupedNumber(allowsDecimal: true, maxFractionDigits: 4))
                                .keyboardType(.decimalPad)
                            Divider()
                            TextField(store.t("Unit"), text: $unit)
                                .frame(maxWidth: 110)
                        }
                        moneyField(store.t("Unit price"), text: $unitPriceText)
                        moneyField(store.t("Buy price"), text: $buyPriceText)
                        moneyField(store.t("Buy total"), text: $buyTotalText)
                        HStack {
                            Text(store.t("Current value"))
                                .foregroundStyle(AppTheme.muted(scheme))
                            Spacer()
                            MoneyText(value: currentValue, language: store.language, size: 15, weight: .semibold)
                        }
                    } else {
                        moneyField(store.t("Value"), text: $valueText)
                    }
                } header: {
                    Text(store.t("Value"))
                } footer: {
                    if isGold {
                        Text(store.t("Gold prices are quoted per tael; chỉ, gram and other units are converted."))
                    }
                }

                if tracksMarketPrice {
                    Section {
                        if isStock {
                            HStack(spacing: 6) {
                                TextField(store.t("Symbol"), text: $symbol)
                                    .fixedSize(horizontal: true, vertical: false)
                                if let displayedPrice {
                                    Text("(\(Money.format(displayedPrice, store.language, currency: false)))")
                                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(AppTheme.accentStrong(scheme))
                                        .fixedSize()
                                }
                                Spacer(minLength: 0)
                            }
                            Button {
                                Task { await fetchPrice() }
                            } label: {
                                HStack {
                                    Label(store.t("Fetch price"), systemImage: "arrow.down.circle")
                                    Spacer()
                                    if isFetching { ProgressView() }
                                }
                            }
                            .disabled(isFetching || symbol.trimmingCharacters(in: .whitespaces).isEmpty)
                        } else {
                            Picker(store.t("Gold product"), selection: $goldCode) {
                                ForEach(GoldCatalog.products) { product in
                                    Text(product.label(store.language)).tag(product.code)
                                }
                            }
                            if let shopBuyPrice {
                                HStack {
                                    Text(store.t("Buy-back price"))
                                    Spacer()
                                    MoneyText(value: shopBuyPrice, language: store.language, size: 14, weight: .medium)
                                }
                            }
                            if let shopSellPrice {
                                HStack {
                                    Text(store.t("Market price"))
                                    Spacer()
                                    MoneyText(value: shopSellPrice, language: store.language, size: 14, weight: .medium)
                                }
                            }
                            Button {
                                Task { await fetchPrice() }
                            } label: {
                                HStack {
                                    Label(store.t("Fetch price"), systemImage: "arrow.down.circle")
                                    Spacer()
                                    if isFetching { ProgressView() }
                                }
                            }
                            .disabled(isFetching)
                        }
                    } header: {
                        Text(store.t("Prices"))
                    }
                }

                Section {
                    TextField(store.t("Note"), text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let error {
                    Section {
                        Text(store.t(error))
                            .foregroundStyle(AppTheme.down)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .keyboardDismissOnTapOutside()
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle(store.t(asset == nil ? "Add asset" : "Edit"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.t("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t("Save")) { save() }
                        .fontWeight(.semibold)
                }
            }
            .onChange(of: group) { _, newValue in
                if newValue == .stocks {
                    if symbol.isEmpty { symbol = "" }
                    if unit.isEmpty || unit == "chỉ" { unit = "cổ phần" }
                } else if newValue == .gold {
                    if unit.isEmpty || unit == "cổ phần" { unit = "chỉ" }
                }
                if newValue.tracksUnitsByDefault && !trackUnits {
                    trackUnits = true
                }
            }
            .onChange(of: trackUnits) { _, enabled in
                if enabled && quantityText.isEmpty { quantityText = "1" }
                if enabled && unitPriceText.isEmpty { unitPriceText = valueText }
            }
            .onChange(of: goldCode) { _, code in
                symbol = code
            }
        }
    }

    private func moneyField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: text.groupedNumber(allowsDecimal: false))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 180)
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            error = "Enter a name."
            return
        }

        var quantityValue: Double?
        var priceValue: Int?
        var computedValue: Int

        if trackUnits {
            guard let parsedQuantity = quantity, parsedQuantity > 0,
                  let parsedPrice = unitPrice, parsedPrice > 0 else {
                error = "Enter a valid quantity and price."
                return
            }
            quantityValue = parsedQuantity
            priceValue = parsedPrice
            guard let value = Money.safeInt(parsedQuantity * Double(parsedPrice)) else {
                error = "Enter a valid quantity and price."
                return
            }
            computedValue = value
        } else {
            guard let parsedValue = typedValue, parsedValue > 0 else {
                error = "Enter a valid value."
                return
            }
            computedValue = parsedValue
        }

        let now = ISO8601DateFormatter().string(from: Date())
        var result = asset ?? Asset(name: trimmed, group: group, value: computedValue)
        result.name = trimmed
        result.group = group
        result.value = computedValue
        result.quantity = trackUnits ? quantityValue : nil
        result.unit = trackUnits ? (unit.trimmingCharacters(in: .whitespaces).isEmpty ? nil : unit.trimmingCharacters(in: .whitespaces)) : nil
        result.unitPrice = trackUnits ? priceValue : nil
        result.buyPrice = trackUnits ? Money.parse(buyPriceText) : nil
        result.buyTotal = trackUnits ? Money.parse(buyTotalText) : nil
        result.shopBuyPrice = shopBuyPrice
        result.shopSellPrice = shopSellPrice
        result.priceKind = isStock ? .stock : isGold ? .gold : nil
        result.symbol = isStock
            ? symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            : isGold ? goldCode : nil
        result.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        result.updatedAt = now
        result.createdAt = asset?.createdAt ?? now

        onSave(result)
        dismiss()
    }

    @MainActor
    private func fetchPrice() async {
        isFetching = true
        defer { isFetching = false }
        let service = QuoteService()
        do {
            if isStock {
                let trimmed = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard !trimmed.isEmpty else {
                    error = "Symbol is required for live stock prices."
                    return
                }
                let quote = try await service.fetchStock(symbol: trimmed)
                symbol = trimmed
                priceSymbol = trimmed
                unitPriceText = String(quote.market)
                trackUnits = true
                if quantityText.isEmpty || quantityText == "0" { quantityText = "1" }
                if unit.isEmpty { unit = "cổ phần" }
                store.showToast(store.t("Price updated"))
            } else {
                let quotes = try await service.fetchGold()
                guard let quote = quotes.first(where: { $0.symbol == goldCode }) else {
                    error = "Invalid price data"
                    return
                }
                shopBuyPrice = GoldCatalog.pricePerUnit(quote, basis: .buyBack, unit: unit)
                shopSellPrice = GoldCatalog.pricePerUnit(quote, basis: .market, unit: unit)
                let basis = store.data.settings.goldBasis == .buyBack ? shopBuyPrice : shopSellPrice
                unitPriceText = String(basis ?? 0)
                trackUnits = true
                if quantityText.isEmpty || quantityText == "0" { quantityText = "1" }
                store.showToast(store.t("Price updated"))
            }
        } catch {
            self.error = "Fetch failed."
        }
    }
}
