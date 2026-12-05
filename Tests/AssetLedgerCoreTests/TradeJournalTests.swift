import Testing
@testable import AssetLedgerCore

@Suite("Trade journal")
struct TradeJournalTests {
    private func buy(
        _ data: inout LedgerData,
        symbol: String = "FPT",
        date: String = "2026-01-05",
        quantity: Double = 1_000,
        price: Int = 100_000,
        fees: Int = 150_000,
        taxes: Int = 0
    ) throws -> StockTradeFill {
        try TradeJournal.record(
            TradeFillInput(
                symbol: symbol,
                date: date,
                side: .buy,
                quantity: quantity,
                price: price,
                fees: fees,
                taxes: taxes
            ),
            in: &data
        )
    }

    @Test func buyCreatesHoldingWithCostBasis() throws {
        var data = LedgerData()
        _ = try buy(&data)

        #expect(data.assets.count == 1)
        let asset = try #require(data.assets.first)
        #expect(asset.group == .stocks)
        #expect(asset.symbol == "FPT")
        #expect(asset.quantity == 1_000)
        #expect(asset.value == 100_000_000)
        #expect(asset.buyTotal == 100_150_000)
        #expect(asset.buyPrice == 100_150)
        #expect(asset.archived == false)
        #expect(data.tradeFills.count == 1)
    }

    @Test func sellReducesHoldingAndRealisesProfit() throws {
        var data = LedgerData()
        _ = try buy(&data)

        let fill = try TradeJournal.record(
            TradeFillInput(
                symbol: "fpt",
                date: "2026-01-06",
                side: .sell,
                quantity: 400,
                price: 110_000,
                fees: 66_000,
                taxes: 44_000
            ),
            in: &data
        )

        #expect(fill.side == .sell)
        #expect(fill.realizedPnl == 3_830_000)
        #expect(fill.costBasisRemoved == 40_060_000)
        let asset = try #require(data.assets.first)
        #expect(asset.quantity == 600)
        #expect(asset.buyTotal == 60_090_000)
        #expect(asset.value == 60_000_000)
        #expect(asset.archived == false)
    }

    @Test func deletingLatestFillRestoresPosition() throws {
        var data = LedgerData()
        _ = try buy(&data)
        let sell = try TradeJournal.record(
            TradeFillInput(
                symbol: "FPT", date: "2026-01-06", side: .sell,
                quantity: 400, price: 110_000, fees: 66_000, taxes: 44_000
            ),
            in: &data
        )

        try TradeJournal.deleteLatest(fillId: sell.id, in: &data)
        let asset = try #require(data.assets.first)
        #expect(asset.quantity == 1_000)
        #expect(asset.buyTotal == 100_150_000)
        #expect(asset.value == 100_000_000)
        #expect(data.tradeFills.count == 1)
    }

    @Test func rejectsOutOfOrderFill() throws {
        var data = LedgerData()
        _ = try buy(&data, date: "2026-01-05")

        #expect {
            try buy(&data, date: "2026-01-04")
        } throws: { error in
            (error as? TradeFillError)?.code == .outOfOrder
        }
    }

    @Test func rejectsSellingMoreThanHeld() throws {
        var data = LedgerData()
        _ = try buy(&data)

        #expect {
            try TradeJournal.record(
                TradeFillInput(
                    symbol: "FPT", date: "2026-01-06", side: .sell,
                    quantity: 2_000, price: 110_000, fees: 0, taxes: 0
                ),
                in: &data
            )
        } throws: { error in
            (error as? TradeFillError)?.code == .insufficientQuantity
        }
    }

    @Test func onlyLatestFillCanBeDeleted() throws {
        var data = LedgerData()
        let first = try buy(&data, date: "2026-01-05")
        _ = try buy(&data, date: "2026-01-06")

        #expect {
            try TradeJournal.deleteLatest(fillId: first.id, in: &data)
        } throws: { error in
            (error as? TradeFillError)?.code == .notLatestFill
        }
    }

    @Test func rejectsInvalidSymbol() {
        var data = LedgerData()
        let input = TradeFillInput(
            symbol: "FPT!", date: "2026-01-05", side: .buy,
            quantity: 100, price: 100_000, fees: 0, taxes: 0
        )
        do {
            _ = try TradeJournal.record(input, in: &data)
            Issue.record("Expected an invalid-symbol error")
        } catch let error as TradeFillError {
            #expect(error.code == .invalidSymbol)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func backupRoundTripKeepsTradeFills() throws {
        var data = LedgerData()
        _ = try buy(&data)

        let raw = try BackupCodec.export(data)
        let restored = try BackupCodec.importBackup(raw, currentSettings: AppSettings())
        #expect(restored.tradeFills.count == 1)
        #expect(restored.tradeFills.first?.symbol == "FPT")
        #expect(restored.assets.first?.quantity == 1_000)
    }

    @Test func importingLegacyBackupWithoutFillsSucceeds() throws {
        let json = """
        {
          "format": "asset-ledger-backup",
          "version": 3,
          "exportedAt": "2026-01-01T00:00:00Z",
          "encrypted": false,
          "data": {
            "assets": [],
            "liabilities": [],
            "activities": [],
            "snapshots": [],
            "quotes": [],
            "preferences": { "goldBasis": "buyBack", "themeMode": "system" }
          }
        }
        """
        let restored = try BackupCodec.importBackup(json, currentSettings: AppSettings())
        #expect(restored.tradeFills.isEmpty)
    }

    // MARK: - Cash movements

    @Test func tradeCashBucketIsCreatedOnceAndCanReuseNegativeBalance() throws {
        var data = LedgerData()
        let first = TradeCash.ensureAsset(&data)
        let second = TradeCash.ensureAsset(&data)
        #expect(first == second)
        #expect(data.assets.count == 1)
        #expect(data.assets.first?.group == .cash)
        #expect(data.assets.first?.name == TradeCash.assetName)

        try TradeCash.apply(delta: 5_000_000, toAsset: first, in: &data)
        #expect(data.assets.first?.value == 5_000_000)
        try TradeCash.apply(delta: -8_000_000, toAsset: first, in: &data)
        #expect(data.assets.first?.value == -3_000_000)
    }

    @Test func tradeCashApplyRejectsMissingAsset() {
        var data = LedgerData()
        #expect(throws: TradeCashError.self) {
            try TradeCash.apply(delta: 100, toAsset: "missing", in: &data)
        }
    }

    @Test func sellAddsProceedsToTradeCashAndUndoReverses() throws {
        var data = LedgerData()
        _ = try buy(&data)

        let sell = TradeFillInput(
            symbol: "FPT", date: "2026-01-06", side: .sell,
            quantity: 400, price: 110_000, fees: 66_000, taxes: 44_000
        )
        let fill = try TradeJournal.record(sell, cash: .tradeCash, cashDelta: 43_890_000, in: &data)

        let bucket = try #require(data.assets.first { $0.name == TradeCash.assetName })
        #expect(bucket.group == .cash)
        #expect(bucket.value == 43_890_000)
        #expect(fill.cashAssetId == bucket.id)
        #expect(fill.cashDelta == 43_890_000)

        try TradeJournal.deleteLatest(fillId: fill.id, in: &data)
        #expect(data.assets.first { $0.id == bucket.id }?.value == 0)
        #expect(data.assets.first { $0.symbol == "FPT" }?.quantity == 1_000)
        #expect(data.tradeFills.count == 1)
    }

    @Test func buyDeductsFromChosenAssetAndUndoRefunds() throws {
        var data = LedgerData()
        let cash = Asset(name: "Tiền mặt", group: .cash, value: 200_000_000)
        data.assets = [cash]

        let fill = try TradeJournal.record(
            TradeFillInput(
                symbol: "FPT", date: "2026-01-05", side: .buy,
                quantity: 1_000, price: 100_000, fees: 150_000, taxes: 0
            ),
            cash: .asset(cash.id),
            cashDelta: -100_150_000,
            in: &data
        )

        #expect(data.assets.first { $0.id == cash.id }?.value == 99_850_000)
        #expect(fill.cashAssetId == cash.id)
        #expect(fill.cashDelta == -100_150_000)

        try TradeJournal.deleteLatest(fillId: fill.id, in: &data)
        #expect(data.assets.first { $0.id == cash.id }?.value == 200_000_000)
        #expect(data.assets.first { $0.symbol == "FPT" }?.quantity == 0)
        #expect(data.assets.first { $0.symbol == "FPT" }?.archived == true)
    }

    @Test func externalSourceLeavesAssetsUntouched() throws {
        var data = LedgerData()
        let fill = try TradeJournal.record(
            TradeFillInput(
                symbol: "FPT", date: "2026-01-05", side: .buy,
                quantity: 1_000, price: 100_000, fees: 150_000, taxes: 0
            ),
            cash: .external,
            cashDelta: -100_150_000,
            in: &data
        )
        #expect(data.assets.count == 1)
        #expect(data.assets.first?.group == .stocks)
        #expect(fill.cashAssetId == nil)
        #expect(fill.cashDelta == nil)
    }

    @Test func missingSourceAssetFailsBeforeChangingData() {
        var data = LedgerData()
        let input = TradeFillInput(
            symbol: "FPT", date: "2026-01-05", side: .buy,
            quantity: 1_000, price: 100_000, fees: 150_000, taxes: 0
        )
        #expect {
            try TradeJournal.record(input, cash: .asset("missing"), cashDelta: -100_150_000, in: &data)
        } throws: { error in
            (error as? TradeCashError) == .assetMissing
        }
        #expect(data.assets.isEmpty)
        #expect(data.tradeFills.isEmpty)
    }

    @Test func backupRoundTripKeepsCashMovement() throws {
        var data = LedgerData()
        _ = try buy(&data)
        let sell = TradeFillInput(
            symbol: "FPT", date: "2026-01-06", side: .sell,
            quantity: 400, price: 110_000, fees: 66_000, taxes: 44_000
        )
        _ = try TradeJournal.record(sell, cash: .tradeCash, cashDelta: 43_890_000, in: &data)

        let restored = try BackupCodec.importBackup(
            try BackupCodec.export(data),
            currentSettings: AppSettings()
        )
        #expect(restored.tradeFills.last?.cashDelta == 43_890_000)
        #expect(restored.assets.contains { $0.name == TradeCash.assetName })
    }
}
