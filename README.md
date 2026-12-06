# Asset Ledger iOS

Native SwiftUI app for iPhone and iPad, based on the `asset-app` web/PWA project.
The app is offline-first and stores everything locally in a JSON file in
Application Support. It uses SwiftUI, Swift Charts and the shared Swift domain
core from `AssetLedger/Core`.

## Open and run

Requirements:

- macOS with Xcode 16 or newer
- iOS 17.0+ / iPadOS 17.0+

Steps:

1. Open `AssetLedger.xcodeproj` in Xcode.
2. Select the `AssetLedger` scheme.
3. Choose an iPhone or iPad simulator.
4. Set your development team in **Signing & Capabilities** if you want to run on
   a device.
5. Press **Run**.

The bundle identifier is `com.assetledger.ios`; change it to your own before
publishing.

### Signing and destinations

- **Simulator**: choose a concrete simulator such as **iPhone 17 Pro** in the
  destination menu. Do **not** choose “Any iOS Device (arm64)” — that destination
  can build but cannot run. Simulator builds do not need a development team.
- **Real device**: select your team in **Signing & Capabilities**, connect and
  trust the device, enable **Developer Mode** on it, and use a unique bundle
  identifier. A free Personal Team works for local testing, but the provisioning
  profile expires after 7 days.

The project has been built and launched successfully on the iPhone 17 Pro
simulator (iOS 26.3 runtime, deployment target iOS 17).

## What is included

- **Overview**: net worth, assets/liabilities, allocation donut, group totals,
  gain/loss pills and recent activity.
- **Assets**: add/edit/archive/delete assets; quantity and unit price; cost basis
  (`buyPrice` / `buyTotal`); gold shop buy-in/sell-out prices; stocks with
  symbols. Liabilities can be managed from the same screen.
- **Activity**: income, expenses, interest paid/received, dividends and principal
  repaid, linked to an asset, with monthly grouping and quarter summary.
- **Tools**: the same investment toolkit as the web app.
  - **Pre-earnings simulator**: size a trim by sell percentage or target weight,
    set fees/tax/price band/T+, cover ratio and up to three probability scenarios;
    shows post-earnings outcomes, break-even prices, a max-loss trim suggestion,
    a mean-variance suggestion, a sensitivity chart and table, a heatmap, limit-lock
    and T+ tables, a three-way comparison, saved plans, a multi-holding portfolio
    with common shocks, and an actual-results journal. State is stored separately
    and can be exported/restored as the same `v: 3` JSON as the web tool.
  - **Stock trade journal**: record buys and sells, keep tracked share quantities
    and weighted-average cost basis in sync, track realized P&L and execution
    variance, and undo only the latest fill per symbol. A confirmation sheet can
    also move the cash: sales add net proceeds to the **Tiền bán cổ phiếu** cash
    asset, and purchases deduct from a chosen cash/savings asset or use an
    external source without touching assets. Undo reverses the cash movement too.
  - **Portfolio allocation and price simulation**: stock exposure by ticker and
    sector with a 40% concentration flag, plus an interactive slider that
    simulates a stock price drop (left) or rise (right).
  - **Gold prices**: a buy/sell board for gold bars and rings from vang.today,
    with tael/chỉ/gram conversion, spread and the last update time. Cached
    quotes keep the board readable offline.
- **Reports**: capture the current quarter, capture by exact date, add/edit
  manual past periods, snapshot history, stacked composition chart with a date
  range, allocation donut and net-worth bridge.
- **Live prices**: stock quotes come directly from DNSE (no proxy or worker
  needed) and gold quotes from vang.today. Prices are cached in the local store.
- **Settings**: Vietnamese/English, system/light/dark theme, gold valuation basis,
  price refresh, backup export/import and erase-all.
- **Optional iCloud sync**: a local-first CloudKit private-database sync for the
  financial document, with deterministic per-entity conflict handling and a
  status section in Settings. Disabled by default until the iCloud capability,
  entitlement and build flag are configured (see below).
- **iPad**: `NavigationSplitView` sidebar layout. iPhone uses a five-tab bar and
  opens Settings from the Overview toolbar.
- **Backup compatibility**: exports and imports the same
  `asset-ledger-backup` v3 JSON format as the web app, including stock trade
  fills. Encrypted backups are rejected with a clear message for now.

Not ported yet from the web app: PDF export and backup encryption.

## Project layout

```
asset-ios/
  AssetLedger/
    Core/                 Shared, UI-free domain layer
      Models.swift        Assets, liabilities, activities, snapshots, trade fills, settings
      LedgerMath.swift    Totals, allocation, flows, bridge, gain/loss
      Periods.swift       Quarters and date periods
      Formatting.swift    VND parsing/formatting, date text
      Quotes.swift        Stock/gold quote parsing and networking
      PreEarnings.swift   Pre-earnings trim/scenario engine and tool models
      PortfolioRisk.swift Concentration and stock price stress test
      TradeJournal.swift  Buy/sell fills and weighted-average cost basis
      Backup.swift        Web-compatible v3 backup + local JSON persistence
      Localization.swift  Vietnamese strings (English is the key)
    App/
      AppStore.swift      Observable store, CRUD, prices, backup, persistence
      Tools/              Pre-earnings tool state and persistence
      Theme.swift         Palette, cards, light/dark styling
      Components/         Shared cards, rows, pills, money labels and tool controls
      Views/              Overview, Assets, Activity, Reports, Tools, Settings, editors
    Resources/
      Assets.xcassets     App icon and accent colour
  Tests/
    AssetLedgerCoreTests/ Swift Testing coverage for the domain layer
  Package.swift           SwiftPM package for running the core tests
  AssetLedger.xcodeproj
```

## Tests

The domain layer has no UIKit/SwiftUI dependency, so it can be tested without a
simulator:

```bash
cd asset-ios
swift test
```

The app sources also type-check against the iOS 17 SDK:

```bash
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
swiftc -typecheck -sdk "$SDK" -target arm64-apple-ios17.0 -swift-version 5 \
  $(find AssetLedger/Core AssetLedger/App -name '*.swift')
```

## iCloud sync (optional)

The app is local-first: every edit is written to `ledger.json` first. iCloud
sync is a separate layer that only mirrors the financial document (assets,
liabilities, activities, snapshots and stock trade fills) through the CloudKit
private database. Quotes, device preferences (language/theme/onboarding) and the
pre-earnings toolkit data stay local.

CloudKit is compiled in but **disabled by default** because the current signing
profile does not include the iCloud capability. Without it the app still builds
and runs, and Settings shows **Not configured**.

Requirements:

- An Apple Developer Program team. A free Personal Team cannot enable
  iCloud/CloudKit.
- The CloudKit container identifier `iCloud.com.assetledger.ios` (or update both
  `CloudSyncConfig.containerIdentifier` and `Config/AssetLedger.entitlements`).

Manual setup in Xcode:

1. **Signing & Capabilities → + Capability → iCloud**, check **CloudKit** and add
   the container `iCloud.com.assetledger.ios`.
2. Add **Push Notifications** and enable **Background Modes → Remote
   notifications** (used for CloudKit change notifications; launch/foreground
   sync works without push).
3. Use `Config/AssetLedger.entitlements` as the target's
   `CODE_SIGN_ENTITLEMENTS`. Xcode normally creates this when the iCloud
   capability is added; merge the two files if needed.
4. Add `CLOUDKIT_ENABLED` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS` for both Debug
   and Release.
5. Confirm the App ID for `com.assetledger.ios` has iCloud enabled in the Apple
   Developer portal, then regenerate the provisioning profile.
6. Test with two devices signed in to the same Apple Account. Unit tests cannot
   verify real CloudKit delivery.

How the sync works:

- A local tracker diffs each save and assigns per-entity modification
  timestamps. Changes are debounced (1.2 s) and uploaded as one versioned
  `LedgerDocument` record.
- Sync runs at launch, on foreground, after CloudKit notifications (when push is
  configured), and from **Settings → iCloud Sync → Sync now**.
- Fetching skips the payload when the server revision has not changed.
- Conflicts are resolved deterministically per entity: newest modification wins,
  an explicit deletion wins a timestamp tie, and canonical JSON breaks remaining
  ties. Snapshots are deduplicated by period.
- Restoring a backup merges by timestamps instead of deleting records missing
  from the backup. **Erase all data** creates tombstones so the deletion
  propagates to other devices.
- The sync status (not configured, unavailable, signed out, syncing, up to date,
  failed) is shown in Settings.

Known limitations:

- Real multi-device CloudKit behavior requires devices and an iCloud account; it
  is not claimed to be verified by simulator or unit tests.
- The payload is a single CKAsset. Very large ledgers could eventually exceed
  practical sync sizes; there is no chunking yet.
- Conflict resolution relies on device clocks. Large clock skew can affect which
  edit wins.
- Restoring a backup with different IDs for the same real-world asset cannot be
  deduplicated automatically (snapshot periods are deduplicated).
- Concurrent trades on the same symbol merge per entity: the newest holding
  snapshot wins while both journal fills are kept, so the holding may need a
  manual check.
- **Erase all** tombstones the records known to this device. Records created on
  another device that this device has not synced yet can reappear on the next
  merge.

## Data

The local store is `Application Support/AssetLedger/ledger.json`. Backups use the
same format as the web app, so an existing web backup can be imported from
**Settings → Import backup**. Snapshot totals are normalised on import.

The pre-earnings toolkit keeps its own state in
`Application Support/AssetLedger/pre-earnings.json`. Use the simulator's menu to
export/restore the same `v: 3` JSON file shape as the web tool. Trade fills are
part of the main ledger and main backup.

iCloud synchronization keeps its tracker state (device ID, per-entity timestamps,
tombstones and the last server revision) in
`Application Support/AssetLedger/sync-state.json`. This file is not part of
backups and can be deleted to force a full merge on the next sync.

All amounts are whole Vietnamese dong. Gold gain/loss always uses the shop
buy-in price (what you receive when selling).

## License

Released under the MIT License. See [LICENSE](./LICENSE). The web companion
project is released under the same license.

The iOS app has no third-party source dependencies; see
[THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md).

## Disclaimer

Asset Ledger is a personal record-keeping tool, not financial, tax, or
investment advice. Use it at your own risk. Live stock and gold prices come from
third-party services and may be delayed, incomplete, or unavailable. Keep
independent backups of important data.
