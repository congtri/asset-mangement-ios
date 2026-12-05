import Testing
@testable import AssetLedgerCore

@Suite("Backup and quotes")
struct BackupAndQuoteTests {
    @Test func importsWebBackupAndNormalisesSnapshots() throws {
        let json = """
        {
          "format": "asset-ledger-backup",
          "version": 3,
          "exportedAt": "2026-11-30T11:09:34.988Z",
          "encrypted": false,
          "data": {
            "assets": [
              {
                "id": "a1",
                "name": "Tiền gửi",
                "group": "savings",
                "value": 100000000,
                "archived": false,
                "createdAt": "2026-11-28T09:11:29.451Z",
                "updatedAt": "2026-11-28T09:11:29.451Z"
              }
            ],
            "liabilities": [],
            "activities": [],
            "snapshots": [
              {
                "id": "s1",
                "period": "2025-Q4",
                "groups": {
                  "cash": 0,
                  "savings": 100000000,
                  "stocks": 0,
                  "gold": 0,
                  "realEstate": 0,
                  "other": 0
                },
                "liabilities": 20000000,
                "total": 142000000,
                "origin": "imported",
                "createdAt": "2026-11-30T11:09:34.988Z"
              }
            ],
            "quotes": [],
            "preferences": {
              "goldBasis": "market",
              "themeMode": "dark"
            }
          }
        }
        """

        var current = AppSettings()
        current.language = .vi

        let restored = try BackupCodec.importBackup(json, currentSettings: current)
        #expect(restored.assets.count == 1)
        #expect(restored.snapshots.first?.origin == .manual)
        #expect(restored.snapshots.first?.total == 80_000_000)
        #expect(restored.settings.goldBasis == .market)
        #expect(restored.settings.themeMode == .dark)
        #expect(restored.settings.language == .vi)
        #expect(restored.settings.onboardingComplete)
    }

    @Test func backupRoundTripPreservesData() throws {
        var data = LedgerData.demo
        data.settings.language = .en
        data.settings.goldBasis = .buyBack
        let raw = try BackupCodec.exportString(data)

        let restored = try BackupCodec.importBackup(raw, currentSettings: AppSettings())
        #expect(restored.assets.count == data.assets.count)
        #expect(restored.liabilities.count == data.liabilities.count)
        #expect(restored.activities.count == data.activities.count)
        #expect(restored.snapshots.count == data.snapshots.count)
        #expect(restored.settings.goldBasis == .buyBack)
    }

    @Test func rejectsEncryptedBackup() {
        let json = """
        {"format":"asset-ledger-backup","version":3,"exportedAt":"2026-01-01T00:00:00Z","encrypted":true,"data":"cipher"}
        """
        #expect(throws: BackupError.self) {
            try BackupCodec.importBackup(json, currentSettings: AppSettings())
        }
    }

    @Test func parsesStockQuote() throws {
        let json = #"{"c":[18.5,19.1],"t":[1699990000,1700000000]}"#
        let quote = try QuoteParser.dnseStock(fromJSON: json, symbol: "PVT")
        #expect(quote.id == "stock:PVT")
        #expect(quote.market == 19_100)
        #expect(quote.buyBack == 19_100)
        #expect(quote.source == .dnse)
    }

    @Test func rejectsStockQuoteWithoutPrice() {
        #expect(throws: QuoteError.self) {
            try QuoteParser.dnseStock(fromJSON: #"{"c":[],"t":[]}"#, symbol: "PVT")
        }
    }

    @Test func parsesGoldQuoteAndConvertsUnits() throws {
        let json = """
        {
          "success": true,
          "timestamp": 1700000000,
          "prices": {
            "SJL1L10": { "buy": 129500000, "sell": 134500000, "currency": "VND" }
          }
        }
        """
        let quotes = try QuoteParser.gold(fromJSON: json)
        #expect(quotes.count == 1)
        #expect(quotes.first?.market == 134_500_000)
        #expect(quotes.first?.buyBack == 129_500_000)
        let perChi = GoldCatalog.pricePerUnit(quotes[0], basis: .buyBack, unit: "chỉ")
        #expect(perChi == 12_950_000)
        #expect(GoldCatalog.unitFactor("lượng") == 1)
        #expect(abs(GoldCatalog.unitFactor("gram") - 1 / 37.5) < 0.000001)
    }
}
