import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var showExporter = false
    @State private var showImporter = false
    @State private var exportDocument = BackupDocument(data: Data())
    @State private var showEraseAlert = false

    var body: some View {
        Form {
            Section(store.t("Language")) {
                Picker(store.t("Language"), selection: Binding(
                    get: { store.data.settings.language },
                    set: { store.setLanguage($0) }
                )) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.label).tag(language)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(store.t("Appearance")) {
                Picker(store.t("Appearance"), selection: Binding(
                    get: { store.data.settings.themeMode },
                    set: { store.setTheme($0) }
                )) {
                    ForEach(ThemeMode.allCases) { mode in
                        Text(mode.label(store.language)).tag(mode)
                    }
                }
            }

            Section(store.t("Gold valuation")) {
                Picker(store.t("Gold valuation"), selection: Binding(
                    get: { store.data.settings.goldBasis },
                    set: { store.setGoldBasis($0) }
                )) {
                    ForEach(GoldBasis.allCases) { basis in
                        Text(basis.label(store.language)).tag(basis)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button {
                    Task { await store.refreshPrices() }
                } label: {
                    HStack {
                        Label(store.t("Refresh prices"), systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if store.isRefreshing { ProgressView() }
                    }
                }
                .disabled(store.isRefreshing)
            } header: {
                Text(store.t("Prices"))
            } footer: {
                Text(store.t("Stock prices come directly from DNSE. Gold quotes come from vang.today."))
            }

            SyncStatusSection(sync: store.syncManager)

            Section {
                Button {
                    do {
                        exportDocument = BackupDocument(data: try store.backupData())
                        showExporter = true
                    } catch {
                        store.showToast(store.t("Save failed. Try again."), error: true)
                    }
                } label: {
                    Label(store.t("Export backup"), systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    Label(store.t("Import backup"), systemImage: "square.and.arrow.down")
                }
                HStack {
                    Text(store.t("Last backup"))
                    Spacer()
                    Text(store.data.settings.lastBackupAt.map { DateText.dateTime($0, store.language) } ?? store.t("Never"))
                        .foregroundStyle(AppTheme.muted(scheme))
                }
                HStack {
                    Text(store.t("Last restore"))
                    Spacer()
                    Text(store.data.settings.lastRestoreAt.map { DateText.dateTime($0, store.language) } ?? store.t("Never"))
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            } header: {
                Text(store.t("Backup & restore"))
            } footer: {
                Text(store.t("Backups stay independent of iCloud. If sync is enabled, restoring a backup merges it with iCloud data by newest change instead of creating duplicates."))
            }

            Section {
                Button(role: .destructive) {
                    showEraseAlert = true
                } label: {
                    Label(store.t("Erase all data"), systemImage: "trash")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.t("This permanently removes all local data."))
                    if store.syncManager.isConfigured {
                        Text(store.t("With iCloud sync enabled, erasing also removes the synced copy on your other devices."))
                    }
                }
            }

            Section(store.t("About")) {
                HStack {
                    Text("Asset Ledger")
                    Spacer()
                    Text("v1.0.0")
                        .foregroundStyle(AppTheme.muted(scheme))
                }
                Text(store.t("Offline-first net-worth tracker for iPhone and iPad."))
                    .font(.footnote)
                    .foregroundStyle(AppTheme.muted(scheme))
                Text(store.t("Local data stays on this device."))
                    .font(.footnote)
                    .foregroundStyle(AppTheme.muted(scheme))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(store.t("Settings"))
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: BackupCodec.exportFileName()
        ) { result in
            if case .success = result {
                store.showToast(store.t("Backup exported"))
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                do {
                    try store.importBackup(from: url)
                } catch BackupError.encrypted {
                    store.showToast(store.t("Encrypted backups are not supported yet."), error: true)
                } catch {
                    store.showToast(store.t("Could not import backup."), error: true)
                }
            case .failure:
                store.showToast(store.t("Could not import backup."), error: true)
            }
        }
        .alert(store.t("Erase all data"), isPresented: $showEraseAlert) {
            Button(store.t("Erase"), role: .destructive) {
                store.eraseAllData()
            }
            Button(store.t("Cancel"), role: .cancel) {}
        } message: {
            Text(store.t("This permanently removes all local data."))
        }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
