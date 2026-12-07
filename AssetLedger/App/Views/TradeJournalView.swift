import SwiftUI

struct TradeJournalView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var symbol = ""
    @State private var date = Date()
    @State private var side: TradeSide = .buy
    @State private var quantity = ""
    @State private var price = ""
    @State private var fees = "0,15"
    @State private var taxes = "0,1"
    @State private var plannedPrice = ""
    @State private var sector = ""
    @State private var note = ""
    @State private var error: String?
    @State private var fillToDelete: StockTradeFill?
    @State private var pendingTrade: PendingTrade?
    @State private var settlementUpdateCash = true
    @State private var fundingSource: FundingSource = .external
    @State private var settlementError: String?
    @State private var isSaving = false

    private struct PendingTrade: Identifiable {
        let id = UUID()
        let input: TradeFillInput
    }

    private enum FundingSource: Hashable {
        case external
        case asset(String)
    }

    private var tradeCashAsset: Asset? {
        TradeCash.asset(in: store.data)
    }

    private var cashAssets: [Asset] {
        store.data.assets
            .filter { !$0.archived && ($0.group == .cash || $0.group == .savings) }
            .sorted { left, right in
                let leftIsTradeCash = left.name == TradeCash.assetName
                let rightIsTradeCash = right.name == TradeCash.assetName
                if leftIsTradeCash != rightIsTradeCash { return leftIsTradeCash }
                return left.value > right.value
            }
    }

    private var pendingDelta: Int {
        guard let input = pendingTrade?.input else { return 0 }
        let gross = input.quantity * Double(input.price)
        let delta = input.side == .sell
            ? gross - Double(input.fees) - Double(input.taxes)
            : -(gross + Double(input.fees) + Double(input.taxes))
        return Money.safeInt(delta) ?? 0
    }

    private func percentValue(_ text: String) -> Double? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite, value >= 0, value <= 100 else {
            return nil
        }
        return value
    }

    private var grossPreview: Int? {
        guard let quantityValue = Money.parseQuantity(quantity),
              quantityValue > 0,
              let priceValue = Money.parse(price),
              priceValue > 0 else { return nil }
        return Money.safeInt(quantityValue * Double(priceValue))
    }

    private var feePreview: Int? {
        guard let grossPreview, let percent = percentValue(fees) else { return nil }
        return Money.safeInt(Double(grossPreview) * percent / 100)
    }

    private var taxPreview: Int? {
        guard side == .sell, let grossPreview, let percent = percentValue(taxes) else { return nil }
        return Money.safeInt(Double(grossPreview) * percent / 100)
    }

    private var sortedFills: [StockTradeFill] {
        store.data.tradeFills.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id > $1.id
        }
    }

    private var latestFillIDs: Set<String> {
        var seen = Set<String>()
        var result = Set<String>()
        for fill in sortedFills where !seen.contains(fill.symbol) {
            result.insert(fill.id)
            seen.insert(fill.symbol)
        }
        return result
    }

    private var realized: Int {
        store.data.tradeFills.reduce(0) { $0 + ($1.realizedPnl ?? 0) }
    }

    private var averageVariance: Double? {
        let planned = store.data.tradeFills.filter { $0.plannedPrice != nil }
        guard !planned.isEmpty else { return nil }
        let total = planned.reduce(0.0) { sum, fill in
            guard let plannedPrice = fill.plannedPrice, plannedPrice > 0 else { return sum }
            return sum + abs(Double(fill.price - plannedPrice)) / Double(plannedPrice)
        }
        return total / Double(planned.count)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                recordCard
                summary
                historyCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .keyboardDismissOnTapOutside()
        .navigationTitle(store.t("Trade journal"))
        .alert(
            store.t("Undo latest trade fill?"),
            isPresented: Binding(
                get: { fillToDelete != nil },
                set: { if !$0 { fillToDelete = nil } }
            ),
            presenting: fillToDelete
        ) { fill in
            Button(store.t("Undo fill"), role: .destructive) {
                undo(fill)
            }
            Button(store.t("Cancel"), role: .cancel) { fillToDelete = nil }
        } message: { _ in
            Text(store.t("This removes the journal entry, reverses its quantity and cost-basis change, and reverses any cash update. Only the latest fill can be undone."))
        }
        .sheet(item: $pendingTrade) { trade in
            settlementSheet(for: trade.input)
        }
    }

    // MARK: - Record form

    private var recordCard: some View {
        ToolCard(
            title: store.t("Record a fill"),
            subtitle: store.t("Costs are included in weighted-average cost basis.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ToolNote(text: store.t("This updates stock holdings. You can also move money in a cash or savings asset when saving; nothing changes until you confirm. Existing holdings are treated as the starting position; do not re-enter trades already included in their quantity and cost basis."))

                HStack(spacing: 8) {
                    field(store.t("Symbol"), text: $symbol, placeholder: "FPT", keyboard: .default)
                        .onChange(of: symbol) { _, newValue in
                            symbol = newValue.uppercased()
                        }
                    DateField(label: store.t("Date"), date: $date, language: store.language, style: .stacked)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(store.t("Trade side"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.muted(scheme))
                    Picker("", selection: $side) {
                        ForEach([TradeSide.buy, TradeSide.sell], id: \.self) { item in
                            Text(item.label(store.language)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack(spacing: 8) {
                    field(store.t("Quantity (shares)"), text: $quantity.groupedNumber(allowsDecimal: false), placeholder: "1.000", keyboard: .numberPad)
                    field(store.t("Execution price"), text: $price.groupedNumber(allowsDecimal: false), placeholder: "100.000")
                }
                HStack(spacing: 8) {
                    field(store.t("Planned price"), text: $plannedPrice.groupedNumber(allowsDecimal: false), placeholder: store.t("Optional"))
                    field(store.t("Sector"), text: $sector, placeholder: store.t("Optional"), keyboard: .default)
                }
                HStack(spacing: 8) {
                    field(store.t("Fee (%)"), text: $fees.groupedNumber(allowsDecimal: true, maxFractionDigits: 2))
                    field(store.t("Sell tax (%)"), text: $taxes.groupedNumber(allowsDecimal: true, maxFractionDigits: 2))
                        .disabled(side == .buy)
                        .opacity(side == .buy ? 0.5 : 1)
                }
                if side == .buy {
                    ToolNote(text: store.t("Tax applies to sells only."))
                }
                if let feePreview {
                    ToolNote(
                        text: "\(store.t("Fee amount")): \(ToolFormat.money(Double(feePreview), store.language))"
                            + (side == .sell && taxPreview != nil
                                ? " · \(store.t("Tax amount")): \(ToolFormat.money(Double(taxPreview ?? 0), store.language))"
                                : "")
                    )
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.t("Thesis / notes"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.muted(scheme))
                    TextEditor(text: $note)
                        .frame(minHeight: 64)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(AppTheme.surface2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let error {
                    ToolErrorText(text: error)
                }

                Button {
                    submit()
                } label: {
                    Text(store.t("Save trade fill"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(.white)
                        .background(AppTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String = "", keyboard: UIKeyboardType = .decimalPad) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.muted(scheme))
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .font(.system(.body, design: .rounded))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AppTheme.surface2(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            ToolTileView(label: store.t("Recorded fills"), value: "\(store.data.tradeFills.count)")
            ToolTileView(
                label: store.t("Realized P&L"),
                value: ToolFormat.signedMoney(Double(realized), store.language),
                tone: realized >= 0 ? AppTheme.up : AppTheme.down
            )
            ToolTileView(
                label: store.t("Average absolute variance vs plan"),
                value: averageVariance.map { Money.percent($0, store.language) } ?? "—"
            )
        }
    }

    // MARK: - History

    private var historyCard: some View {
        ToolCard(
            title: store.t("Trade history"),
            subtitle: store.t("Realized P&L uses weighted-average cost and includes sell fees and taxes.")
        ) {
            if sortedFills.isEmpty {
                ToolNote(text: store.t("No stock trade fills recorded yet."))
            } else {
                VStack(spacing: 0) {
                    ForEach(sortedFills) { fill in
                        fillRow(fill)
                        if fill.id != sortedFills.last?.id {
                            Divider().padding(.leading, 8)
                        }
                    }
                }
            }
        }
    }

    private func fillRow(_ fill: StockTradeFill) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(fill.symbol)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.ink(scheme))
                Text(fill.side.label(store.language))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(fill.side == .buy ? AppTheme.accentStrong(scheme) : Color(hex: 0xA06A1F))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(fill.side == .buy ? AppTheme.accentSoft(scheme) : Color(hex: 0xA06A1F).opacity(0.12))
                    .clipShape(Capsule())
                Text(DateText.short(fill.date, store.language))
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
                Spacer()
                if let realized = fill.realizedPnl {
                    Text(ToolFormat.signedMoney(Double(realized), store.language))
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(realized >= 0 ? AppTheme.up : AppTheme.down)
                }
                if latestFillIDs.contains(fill.id) {
                    Button {
                        fillToDelete = fill
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .foregroundStyle(AppTheme.muted(scheme))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.t("Undo fill"))
                }
            }

            HStack(spacing: 12) {
                detail(store.t("Quantity"), ToolFormat.shares(fill.quantity, store.language))
                detail(store.t("Execution price"), ToolFormat.money(Double(fill.price), store.language))
                if let planned = fill.plannedPrice {
                    detail(store.t("Planned price"), ToolFormat.money(Double(planned), store.language))
                }
                if fill.fees > 0 || fill.taxes > 0 {
                    detail(store.t("Fees") + " / " + store.t("Taxes"), ToolFormat.plainMoney(Double(fill.fees + fill.taxes), store.language))
                }
            }

            if let sector = fill.sector, !sector.isEmpty {
                Text(sector)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
            }
            if let note = fill.note, !note.isEmpty {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted(scheme))
            }
        }
        .padding(.vertical, 9)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.muted(scheme))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.ink(scheme))
        }
    }

    // MARK: - Actions

    private func submit() {
        error = nil
        guard !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = store.t("Enter a valid stock symbol.")
            return
        }
        guard let parsedQuantity = Money.parseQuantity(quantity),
              parsedQuantity.rounded() == parsedQuantity,
              parsedQuantity > 0 else {
            error = store.t("Enter a whole number of shares greater than zero.")
            return
        }
        guard let parsedPrice = Money.parse(price),
              parsedPrice > 0,
              let feePercent = percentValue(fees),
              let taxPercent = side == .sell ? percentValue(taxes) : 0,
              plannedPrice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (Money.parse(plannedPrice).map { $0 > 0 } ?? false) else {
            error = store.t("Check the quantity, price, fees, and taxes.")
            return
        }
        let parsedPlanned = plannedPrice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : Money.parse(plannedPrice)

        guard let grossAmount = Money.safeInt(parsedQuantity * Double(parsedPrice)),
              grossAmount > 0 else {
            error = store.t("Check the quantity, price, fees, and taxes.")
            return
        }
        let feeAmount = Money.safeInt(Double(grossAmount) * feePercent / 100) ?? 0
        let taxAmount = side == .sell
            ? (Money.safeInt(Double(grossAmount) * taxPercent / 100) ?? 0)
            : 0

        let input = TradeFillInput(
            symbol: symbol,
            date: DateText.iso(date),
            side: side,
            quantity: parsedQuantity,
            price: parsedPrice,
            fees: feeAmount,
            taxes: taxAmount,
            plannedPrice: parsedPlanned,
            sector: sector,
            note: note
        )
        KeyboardDismiss.resign()
        pendingTrade = PendingTrade(input: input)
        settlementError = nil
        settlementUpdateCash = true
        if input.side == .buy {
            if let tradeCashAsset {
                fundingSource = .asset(tradeCashAsset.id)
            } else if let first = cashAssets.first {
                fundingSource = .asset(first.id)
            } else {
                fundingSource = .external
            }
        }
    }

    private var selectedFundingAsset: Asset? {
        guard case .asset(let id) = fundingSource else { return nil }
        return store.data.assets.first { $0.id == id }
    }

    private func commit() {
        guard let input = pendingTrade?.input else { return }
        let target: TradeCashTarget
        if input.side == .sell {
            target = settlementUpdateCash ? .tradeCash : .external
        } else if case .asset(let id) = fundingSource {
            target = .asset(id)
        } else {
            target = .external
        }
        let delta = target == .external ? 0 : pendingDelta

        isSaving = true
        defer { isSaving = false }
        do {
            _ = try store.recordTradeFill(input, cash: target, cashDelta: delta)
            quantity = ""
            price = ""
            fees = "0,15"
            taxes = "0,1"
            plannedPrice = ""
            note = ""
            pendingTrade = nil
            settlementError = nil
        } catch let tradeError as TradeFillError {
            settlementError = store.t(tradeError.code.message)
        } catch let cashError as TradeCashError {
            settlementError = store.t(cashError.errorDescription ?? "The selected money source no longer exists.")
        } catch {
            settlementError = store.t("Could not save this trade fill.")
        }
    }

    private func settlementSheet(for input: TradeFillInput) -> some View {
        NavigationStack {
            Form {
                    Section(store.t("Trade summary")) {
                        LabeledContent(store.t("Symbol"), value: input.symbol.uppercased())
                        LabeledContent(store.t("Trade side"), value: input.side.label(store.language))
                        LabeledContent(store.t("Quantity (shares)"), value: ToolFormat.shares(input.quantity, store.language))
                        LabeledContent(store.t("Execution price"), value: ToolFormat.money(Double(input.price), store.language))
                        if input.side == .sell {
                            LabeledContent(store.t("Net proceeds (after fees and taxes)")) {
                                Text(ToolFormat.money(Double(pendingDelta), store.language))
                            }
                        } else {
                            LabeledContent(store.t("Total cost (including fees and taxes)")) {
                                Text(ToolFormat.money(Double(-pendingDelta), store.language))
                            }
                        }
                    }

                    Section {
                        if input.side == .sell {
                            Toggle(store.t("Update assets"), isOn: $settlementUpdateCash)

                            if settlementUpdateCash {
                                LabeledContent(store.t("Add proceeds to"), value: TradeCash.assetName)
                                LabeledContent(store.t("Existing balance")) {
                                    Text(ToolFormat.money(Double(tradeCashAsset?.value ?? 0), store.language))
                                }
                                LabeledContent(store.t("Balance after trade")) {
                                    Text(ToolFormat.money(Double((tradeCashAsset?.value ?? 0) + pendingDelta), store.language))
                                }
                                if tradeCashAsset == nil {
                                    Text(store.t("Will create this item."))
                                        .font(.footnote)
                                        .foregroundStyle(AppTheme.muted(scheme))
                                }
                            } else {
                                Text(store.t("Only save the journal entry, without updating assets."))
                                    .font(.footnote)
                                    .foregroundStyle(AppTheme.muted(scheme))
                            }
                        } else {
                            if cashAssets.isEmpty {
                                Text(store.t("No cash or savings assets available."))
                                    .font(.footnote)
                                    .foregroundStyle(AppTheme.muted(scheme))
                            }

                            Picker(store.t("Money source"), selection: $fundingSource) {
                                ForEach(cashAssets) { asset in
                                    Text("\(asset.name) — \(ToolFormat.money(Double(asset.value), store.language))")
                                        .tag(FundingSource.asset(asset.id))
                                }
                                Text(store.t("Other source (do not deduct any asset)"))
                                    .tag(FundingSource.external)
                            }
                            .pickerStyle(.inline)

                            if let asset = selectedFundingAsset {
                                LabeledContent(store.t("Existing balance")) {
                                    Text(ToolFormat.money(Double(asset.value), store.language))
                                }
                                let after = asset.value + pendingDelta
                                LabeledContent(store.t("Balance after trade")) {
                                    Text(ToolFormat.money(Double(after), store.language))
                                        .foregroundStyle(after < 0 ? AppTheme.down : AppTheme.ink(scheme))
                                }
                                if after < 0 {
                                    Text(store.t("The selected source will go negative."))
                                        .font(.footnote)
                                        .foregroundStyle(AppTheme.down)
                                }
                            } else {
                                Text(store.t("No asset will be changed."))
                                    .font(.footnote)
                                    .foregroundStyle(AppTheme.muted(scheme))
                            }
                        }

                        if let settlementError {
                            ToolErrorText(text: settlementError)
                        }
                    } header: {
                        Text(store.t("Assets"))
                    } footer: {
                        Text(input.side == .sell
                            ? store.t("The proceeds are added to the 'Tiền bán cổ phiếu' cash asset.")
                            : store.t("Cash and savings assets can fund the purchase. Choose another source if the money comes from outside the portfolio."))
                    }

                    Section {
                        Button {
                            commit()
                        } label: {
                            Text(store.t("Confirm and save"))
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(isSaving)
                    }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle(store.t("Confirm trade"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.t("Cancel")) {
                        pendingTrade = nil
                        settlementError = nil
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func undo(_ fill: StockTradeFill) {
        do {
            try store.deleteLatestTradeFill(id: fill.id)
        } catch let tradeError as TradeFillError {
            store.showToast(store.t(tradeError.code.message), error: true)
        } catch {
            store.showToast(store.t("Could not undo this trade fill."), error: true)
        }
        fillToDelete = nil
    }
}
