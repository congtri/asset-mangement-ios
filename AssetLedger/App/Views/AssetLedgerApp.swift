import SwiftUI

@main
struct AssetLedgerApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var tools = PreEarningsStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(tools)
        }
    }
}
