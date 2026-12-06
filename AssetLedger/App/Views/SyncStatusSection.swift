import SwiftUI

struct SyncStatusSection: View {
    @ObservedObject var sync: CloudSyncManager
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Label(store.t(sync.status.titleKey), systemImage: sync.status.systemImage)
                    .foregroundStyle(tint)
                Spacer()
                if sync.status == .syncing {
                    ProgressView()
                }
            }

            if let last = sync.lastSyncAt {
                HStack {
                    Text(store.t("Last sync"))
                    Spacer()
                    Text(DateText.dateTime(SyncClock.now(last), store.language))
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            }

            if sync.isConfigured {
                Button {
                    sync.syncNow()
                } label: {
                    Label(store.t("Sync now"), systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(sync.status == .syncing)
            }
        } header: {
            Text(store.t("iCloud Sync"))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.t(sync.status.detailKey))
                if !sync.isConfigured {
                    Text(store.t("CloudKit is not enabled in this build. Add the iCloud capability, the entitlement, and the CLOUDKIT_ENABLED flag as described in the README."))
                }
            }
        }
    }

    private var tint: Color {
        switch sync.status {
        case .upToDate: return AppTheme.up
        case .failed: return AppTheme.down
        case .syncing: return AppTheme.accentStrong(scheme)
        case .notConfigured, .unavailable, .signedOut: return AppTheme.muted(scheme)
        }
    }
}
