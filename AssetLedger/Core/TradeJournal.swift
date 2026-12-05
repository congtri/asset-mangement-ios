import Foundation

enum TradeFillErrorCode: String, Error, Sendable {
    case invalidSymbol = "invalid-symbol"
    case invalidFill = "invalid-fill"
    case invalidDate = "invalid-date"
    case outOfOrder = "out-of-order"
    case fillNotFound = "fill-not-found"
    case notLatestFill = "not-latest-fill"
    case positionChanged = "position-changed"
    case positionNotFound = "position-not-found"
    case ambiguousPosition = "ambiguous-position"
    case untrackedPosition = "untracked-position"
    case missingCostBasis = "missing-cost-basis"
    case insufficientQuantity = "insufficient-quantity"

    /// English message, matching the web app's `TRADE_ERROR_MESSAGES`.
    var message: String {
        switch self {
        case .invalidSymbol: return "Enter a valid stock symbol."
        case .invalidFill: return "Check the quantity, price, fees, and taxes."
        case .invalidDate: return "Enter a valid trade date."
        case .outOfOrder: return "Trade fills must be entered in date order for each symbol."
        case .fillNotFound: return "This trade fill no longer exists."
        case .notLatestFill: return "Only the latest fill for a symbol can be deleted."
        case .positionChanged: return "The holding changed after this fill, so it cannot be safely undone."
        case .positionNotFound: return "No active holding exists for this symbol. Record a buy first."
        case .ambiguousPosition: return "More than one active holding uses this symbol. Merge them before trading."
        case .untrackedPosition: return "This holding has no tracked share quantity."
        case .missingCostBasis: return "Add a buy price or total cost to this holding before recording a fill."
        case .insufficientQuantity: return "The sell quantity exceeds the tracked holding."
        }
    }
}

struct TradeFillError: LocalizedError, Equatable, Sendable {
    let code: TradeFillErrorCode

    init(_ code: TradeFillErrorCode) {
        self.code = code
    }

    var errorDescription: String? { code.message }
}

struct TradeFillInput: Sendable {
    var symbol: String
    var date: String
    var side: TradeSide
    var quantity: Double
    var price: Int
    var fees: Int
    var taxes: Int
    var plannedPrice: Int?
    var sector: String?
    var note: String?
}

enum TradeCashTarget: Equatable, Sendable {
    /// The dedicated "stock sale proceeds" cash asset, created if missing.
    case tradeCash
    /// An existing asset chosen as the money source.
    case asset(String)
    /// Money from outside the tracked portfolio; no asset changes.
    case external
}

enum TradeCashError: LocalizedError, Equatable, Sendable {
    case assetMissing

    var errorDescription: String? {
        "The selected money source no longer exists."
    }
}

enum TradeCash {
    static let assetName = "Tiền bán cổ phiếu"
    static let note = "Tự động từ nhật ký giao dịch"

    static func asset(in data: LedgerData) -> Asset? {
        data.assets.first { $0.group == .cash && $0.name == assetName }
    }

    @discardableResult
    static func ensureAsset(
        _ data: inout LedgerData,
        now: String = ISO8601DateFormatter().string(from: Date())
    ) -> String {
        if let existing = asset(in: data) { return existing.id }
        let created = Asset(
            name: assetName,
            group: .cash,
            value: 0,
            note: note,
            createdAt: now,
            updatedAt: now
        )
        data.assets.append(created)
        return created.id
    }

    static func apply(
        delta: Int,
        toAsset assetId: String,
        in data: inout LedgerData,
        now: String = ISO8601DateFormatter().string(from: Date())
    ) throws {
        guard let index = data.assets.firstIndex(where: { $0.id == assetId }) else {
            throw TradeCashError.assetMissing
        }
        data.assets[index].value += delta
        data.assets[index].updatedAt = now
    }
}

enum TradeJournal {
    private static let fillFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainFormatter = ISO8601DateFormatter()

    private static func roundVnd(_ value: Double) -> Int {
        Int(value.rounded())
    }

    private static func quantityAfter(_ value: Double) -> Double {
        (value * 100_000_000).rounded() / 100_000_000
    }

    private static func parseDate(_ value: String) -> Date? {
        fillFormatter.date(from: value) ?? plainFormatter.date(from: value)
    }

    private static func costBasisOf(_ asset: Asset) -> Int? {
        if let buyTotal = asset.buyTotal, buyTotal >= 0 {
            return buyTotal
        }
        if let buyPrice = asset.buyPrice, let quantity = asset.quantity {
            let total = roundVnd(Double(buyPrice) * quantity)
            return total >= 0 ? total : nil
        }
        return nil
    }

    static func record(_ input: TradeFillInput, in data: inout LedgerData) throws -> StockTradeFill {
        let symbol = input.symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard symbol.range(of: #"^[A-Z0-9.-]{1,20}$"#, options: .regularExpression) != nil else {
            throw TradeFillError(.invalidSymbol)
        }
        guard Periods.isValidISODate(input.date) else {
            throw TradeFillError(.invalidDate)
        }
        guard input.quantity.isFinite,
              input.quantity > 0,
              input.quantity.rounded() == input.quantity,
              input.price > 0,
              input.fees >= 0,
              input.taxes >= 0,
              input.plannedPrice == nil || (input.plannedPrice ?? 0) > 0 else {
            throw TradeFillError(.invalidFill)
        }
        let grossAmountDouble = input.quantity * Double(input.price)
        guard grossAmountDouble.isFinite,
              grossAmountDouble.rounded() == grossAmountDouble,
              grossAmountDouble <= Double(Int.max) else {
            throw TradeFillError(.invalidFill)
        }
        let grossAmount = Int(grossAmountDouble)

        let activeIndices = data.assets.indices.filter { index in
            let asset = data.assets[index]
            return asset.group == .stocks
                && !asset.archived
                && (asset.symbol ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == symbol
        }
        if activeIndices.count > 1 {
            throw TradeFillError(.ambiguousPosition)
        }

        let symbolFills = data.tradeFills.filter { $0.symbol == symbol }
        if let latestFillDate = symbolFills.map(\.date).max(), input.date < latestFillDate {
            throw TradeFillError(.outOfOrder)
        }
        let latestCreatedAt = symbolFills.map(\.createdAt).max()

        var asset: Asset?
        if let index = activeIndices.first {
            asset = data.assets[index]
        }

        if input.side == .sell, asset == nil {
            throw TradeFillError(.positionNotFound)
        }
        if let current = asset {
            guard let quantity = current.quantity, quantity.isFinite, quantity > 0 else {
                throw TradeFillError(.untrackedPosition)
            }
        }

        let latestMs = latestCreatedAt.flatMap(parseDate)?.timeIntervalSince1970
        let nowDate = Date(timeIntervalSince1970: max(Date().timeIntervalSince1970, (latestMs ?? 0) + 0.001))
        let now = fillFormatter.string(from: nowDate)

        var costBasisRemoved: Int?
        var realizedPnl: Int?

        if input.side == .buy {
            let currentQuantity = asset?.quantity ?? 0
            let currentCost = asset != nil ? costBasisOf(asset!) : 0
            guard let currentCost else { throw TradeFillError(.missingCostBasis) }

            let purchaseCost = grossAmount + input.fees + input.taxes
            let nextCost = currentCost + purchaseCost
            let nextQuantity = quantityAfter(currentQuantity + input.quantity)
            let unitPrice = asset?.unitPrice ?? input.price
            let nextValue = roundVnd(nextQuantity * Double(unitPrice))
            guard nextCost >= 0,
                  nextQuantity.isFinite,
                  unitPrice > 0,
                  nextValue >= 0 else {
                throw TradeFillError(.invalidFill)
            }

            let sector = input.sector?.trimmingCharacters(in: .whitespacesAndNewlines)
            if asset == nil {
                asset = Asset(
                    id: UUID().uuidString.lowercased(),
                    name: symbol,
                    group: .stocks,
                    value: nextValue,
                    quantity: nextQuantity,
                    unit: "share",
                    unitPrice: unitPrice,
                    buyPrice: nextQuantity > 0 ? roundVnd(Double(nextCost) / nextQuantity) : 0,
                    buyTotal: nextCost,
                    priceKind: .stock,
                    symbol: symbol,
                    sector: (sector?.isEmpty == false) ? sector : nil,
                    archived: false,
                    createdAt: now,
                    updatedAt: now
                )
            } else {
                asset!.quantity = nextQuantity
                asset!.unitPrice = unitPrice
                asset!.value = nextValue
                asset!.buyTotal = nextCost
                asset!.buyPrice = nextQuantity > 0 ? roundVnd(Double(nextCost) / nextQuantity) : 0
                asset!.updatedAt = now
                if let sector, !sector.isEmpty {
                    asset!.sector = sector
                }
            }
        } else {
            guard let current = asset, let currentQuantity = current.quantity else {
                throw TradeFillError(.positionNotFound)
            }
            guard input.quantity <= currentQuantity else {
                throw TradeFillError(.insufficientQuantity)
            }
            guard let currentCost = costBasisOf(current) else {
                throw TradeFillError(.missingCostBasis)
            }

            let isFullySold = input.quantity == currentQuantity
            let removed = isFullySold
                ? currentCost
                : roundVnd(Double(currentCost) * input.quantity / currentQuantity)
            let realized = grossAmount - input.fees - input.taxes - removed
            let nextQuantity = quantityAfter(currentQuantity - input.quantity)
            let nextCost = currentCost - removed
            let unitPrice = current.unitPrice ?? input.price
            let nextValue = roundVnd(nextQuantity * Double(unitPrice))
            guard removed >= 0,
                  nextCost >= 0,
                  nextQuantity.isFinite,
                  unitPrice > 0,
                  nextValue >= 0 else {
                throw TradeFillError(.invalidFill)
            }

            costBasisRemoved = removed
            realizedPnl = realized
            asset!.quantity = nextQuantity
            asset!.unitPrice = unitPrice
            asset!.value = nextValue
            asset!.buyTotal = nextCost
            asset!.buyPrice = nextQuantity > 0 ? roundVnd(Double(nextCost) / nextQuantity) : 0
            asset!.archived = nextQuantity == 0
            asset!.updatedAt = now
            if let sector = input.sector?.trimmingCharacters(in: .whitespacesAndNewlines), !sector.isEmpty {
                asset!.sector = sector
            }
        }

        guard let savedAsset = asset else { throw TradeFillError(.invalidFill) }
        let note = input.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fill = StockTradeFill(
            assetId: savedAsset.id,
            symbol: symbol,
            date: input.date,
            side: input.side,
            quantity: input.quantity,
            price: input.price,
            grossAmount: grossAmount,
            fees: input.fees,
            taxes: input.taxes,
            plannedPrice: input.plannedPrice,
            sector: savedAsset.sector,
            note: (note?.isEmpty == false) ? note : nil,
            positionQuantityAfter: savedAsset.quantity ?? 0,
            positionCostAfter: savedAsset.buyTotal ?? 0,
            costBasisRemoved: costBasisRemoved,
            realizedPnl: realizedPnl,
            createdAt: now
        )

        if let index = activeIndices.first {
            data.assets[index] = savedAsset
        } else {
            data.assets.append(savedAsset)
        }
        data.tradeFills.append(fill)
        return fill
    }

    /// Records a fill and optionally moves cash in the same transaction. A
    /// positive `cashDelta` adds money to the target asset; a negative value
    /// deducts it.
    static func record(
        _ input: TradeFillInput,
        cash: TradeCashTarget,
        cashDelta: Int,
        in data: inout LedgerData
    ) throws -> StockTradeFill {
        let now = fillFormatter.string(from: Date())
        var targetId: String?
        var createTradeCash = false

        if cashDelta != 0 {
            switch cash {
            case .external:
                break
            case .asset(let id):
                guard data.assets.contains(where: { $0.id == id }) else {
                    throw TradeCashError.assetMissing
                }
                targetId = id
            case .tradeCash:
                createTradeCash = true
            }
        }

        let fill = try record(input, in: &data)
        var result = fill

        if cashDelta != 0 {
            if createTradeCash {
                targetId = TradeCash.ensureAsset(&data, now: now)
            }
            if let targetId {
                try TradeCash.apply(delta: cashDelta, toAsset: targetId, in: &data, now: now)
                if let index = data.tradeFills.firstIndex(where: { $0.id == fill.id }) {
                    data.tradeFills[index].cashAssetId = targetId
                    data.tradeFills[index].cashDelta = cashDelta
                    result = data.tradeFills[index]
                }
            }
        }
        return result
    }

    static func deleteLatest(fillId: String, in data: inout LedgerData) throws {
        guard let fill = data.tradeFills.first(where: { $0.id == fillId }) else {
            throw TradeFillError(.fillNotFound)
        }

        let symbolFills = data.tradeFills
            .filter { $0.symbol == fill.symbol }
            .sorted {
                if $0.date != $1.date { return $0.date > $1.date }
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                return $0.id > $1.id
            }
        guard symbolFills.first?.id == fill.id else {
            throw TradeFillError(.notLatestFill)
        }

        guard let assetIndex = data.assets.firstIndex(where: { $0.id == fill.assetId }) else {
            throw TradeFillError(.positionChanged)
        }
        let asset = data.assets[assetIndex]
        guard asset.group == .stocks,
              let currentQuantity = asset.quantity,
              let currentCost = costBasisOf(asset),
              currentQuantity == fill.positionQuantityAfter,
              currentCost == fill.positionCostAfter else {
            throw TradeFillError(.positionChanged)
        }

        let costDelta: Int
        if fill.side == .buy {
            costDelta = fill.grossAmount + fill.fees + fill.taxes
        } else if let removed = fill.costBasisRemoved {
            costDelta = removed
        } else {
            throw TradeFillError(.invalidFill)
        }

        let restoredQuantity = quantityAfter(
            fill.side == .buy ? currentQuantity - fill.quantity : currentQuantity + fill.quantity
        )
        let restoredCost = fill.side == .buy ? currentCost - costDelta : currentCost + costDelta
        let unitPrice = asset.unitPrice ?? fill.price
        let restoredValue = roundVnd(restoredQuantity * Double(unitPrice))
        guard restoredQuantity.isFinite,
              restoredQuantity >= 0,
              restoredCost >= 0,
              unitPrice > 0,
              restoredValue >= 0 else {
            throw TradeFillError(.positionChanged)
        }

        data.assets[assetIndex].quantity = restoredQuantity
        data.assets[assetIndex].unitPrice = unitPrice
        data.assets[assetIndex].value = restoredValue
        data.assets[assetIndex].buyTotal = restoredCost
        data.assets[assetIndex].buyPrice = restoredQuantity > 0 ? roundVnd(Double(restoredCost) / restoredQuantity) : 0
        data.assets[assetIndex].archived = restoredQuantity == 0
        data.assets[assetIndex].updatedAt = fillFormatter.string(from: Date())

        if let cashAssetId = fill.cashAssetId, let cashDelta = fill.cashDelta, cashDelta != 0 {
            try? TradeCash.apply(
                delta: -cashDelta,
                toAsset: cashAssetId,
                in: &data,
                now: fillFormatter.string(from: Date())
            )
        }

        data.tradeFills.removeAll { $0.id == fill.id }
    }
}
