import SwiftUI

@main
struct AssetLedgerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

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
