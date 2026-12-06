import Foundation
import Combine
import CloudKit
import UIKit
import os

@MainActor
protocol CloudSyncHost: AnyObject {
    var currentData: LedgerData { get }
    func applySyncedData(_ data: LedgerData)
}

/// Bridges a CloudKit background notification to the async sync. The fetch
/// completion handler is called once, either when sync finishes or after a
/// safety timeout.
@MainActor
enum CloudSyncBackgroundFetch {
    private static var pending: (() -> Void)?

    static func begin(_ completion: @escaping () -> Void) {
        pending?()
        pending = completion
    }

    static func finish() {
        let completion = pending
        pending = nil
        completion?()
    }
}

/// Owns iCloud orchestration, status and local change tracking. It never
/// blocks the main thread: the CloudKit work runs in `CloudKitTransport` and
/// `SyncEngine` actors, and results are applied back on the main actor.
@MainActor
final class CloudSyncManager: ObservableObject {
    @Published private(set) var status: SyncStatus
    @Published private(set) var lastSyncAt: Date?

    private weak var host: CloudSyncHost?
    private let stateStore: SyncStateStore
    private var state: SyncTrackerState?
    private var transport: CloudKitTransport?
    private var engine: SyncEngine?
    private var started = false
    private var syncing = false
    private var debounceTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var retryAttempt = 0
    private var localGeneration = 0
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var cancellables: Set<AnyCancellable> = []
    private let logger = Logger(subsystem: "com.assetledger.ios", category: "cloud-sync")

    var isConfigured: Bool { CloudSyncConfig.isEnabled }

    init(host: CloudSyncHost, stateStore: SyncStateStore = .default) {
        self.host = host
        self.stateStore = stateStore
        self.status = CloudSyncConfig.isEnabled ? .unavailable : .notConfigured
        if let stored = stateStore.load() {
            self.lastSyncAt = SyncClock.date(from: stored.lastSyncAt)
            self.state = stored
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard CloudSyncConfig.isEnabled else {
            status = .notConfigured
            return
        }
        guard !started else {
            syncNow()
            return
        }
        started = true
        if state == nil {
            state = SyncTracker.makeState(data: host?.currentData ?? .empty)
            persistState()
        }

        let transport = CloudKitTransport()
        self.transport = transport
        self.engine = SyncEngine(transport: transport)
        observeNotifications()

        Task {
            await transport.ensureSubscription()
        }
        syncNow()
    }

    func localDataDidChange(previous: LedgerData, current: LedgerData) {
        guard CloudSyncConfig.isEnabled else { return }
        localGeneration &+= 1
        if state == nil {
            state = stateStore.load() ?? SyncTracker.makeState(data: current)
        }
        guard var state else { return }

        let changed = SyncTracker.observe(
            previous: previous,
            current: current,
            state: &state,
            at: SyncClock.now()
        )
        self.state = state
        persistState()

        guard changed, started else { return }
        scheduleDebouncedSync()
    }

    /// A backup restore is merged by timestamps instead of deleting records
    /// that are absent from the backup.
    func resetAfterRestore(_ data: LedgerData) {
        guard CloudSyncConfig.isEnabled else { return }
        var state = self.state ?? SyncTrackerState()
        SyncTracker.resetAfterRestore(data, state: &state)
        self.state = state
        persistState()
        localGeneration &+= 1
        if started { syncNow() }
    }

    /// Erase-all is an explicit destructive action and is propagated to the
    /// other devices with tombstones.
    func resetAfterEraseAll(previous: LedgerData) {
        guard CloudSyncConfig.isEnabled else { return }
        var state = self.state ?? SyncTracker.makeState(data: previous)
        SyncTracker.resetAfterEraseAll(previous: previous, state: &state, at: SyncClock.now())
        self.state = state
        persistState()
        localGeneration &+= 1
        if started { syncNow() }
    }

    // MARK: - Sync

    func syncNow() {
        guard CloudSyncConfig.isEnabled else {
            status = .notConfigured
            CloudSyncBackgroundFetch.finish()
            return
        }
        guard !syncing else { return }
        guard let transport, let engine, let host else {
            CloudSyncBackgroundFetch.finish()
            return
        }

        debounceTask?.cancel()
        syncing = true
        status = .syncing
        beginBackgroundTask()

        Task { @MainActor in
            defer {
                syncing = false
                endBackgroundTask()
                CloudSyncBackgroundFetch.finish()
            }
            let generation = localGeneration
            do {
                if let blocked = SyncAccountGate.blockingStatus(for: try await transport.accountStatus()) {
                    status = blocked
                    return
                }

                var state = self.state ?? SyncTracker.makeState(data: host.currentData)
                let outcome = try await engine.synchronize(ledger: host.currentData, state: state)
                guard generation == localGeneration else {
                    // A local edit happened while the network work was in flight.
                    // Keep the local data and merge again on the next pass.
                    status = .upToDate
                    scheduleDebouncedSync()
                    return
                }
                if outcome.ledger != host.currentData {
                    host.applySyncedData(outcome.ledger)
                }
                state = outcome.state
                self.state = state
                persistState()
                lastSyncAt = SyncClock.date(from: state.lastSyncAt) ?? Date()
                retryAttempt = 0
                retryTask?.cancel()
                status = .upToDate
                logger.info("Cloud sync completed (downloaded=\(outcome.downloaded), uploaded=\(outcome.uploaded))")
            } catch let error as SyncTransportError {
                status = status(for: error)
                logger.error("Cloud sync failed: \(String(describing: error), privacy: .public)")
                scheduleRetryAfterFailure()
            } catch {
                status = .failed
                logger.error("Cloud sync failed: \(error.localizedDescription, privacy: .public)")
                scheduleRetryAfterFailure()
            }
        }
    }

    // MARK: - Helpers

    private func observeNotifications() {
        let center = NotificationCenter.default
        center.publisher(for: .CKAccountChanged)
            .sink { [weak self] _ in
                Task { @MainActor in self?.syncNow() }
            }
            .store(in: &cancellables)
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.syncNow() }
            }
            .store(in: &cancellables)
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.syncNow() }
            }
            .store(in: &cancellables)
        center.publisher(for: .cloudSyncRemoteChange)
            .sink { [weak self] _ in
                Task { @MainActor in self?.syncNow() }
            }
            .store(in: &cancellables)
    }

    private func scheduleDebouncedSync() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    private func scheduleRetryAfterFailure() {
        retryTask?.cancel()
        retryAttempt += 1
        guard retryAttempt <= 3 else { return }
        let delay: UInt64 = [10, 30, 60][retryAttempt - 1] * 1_000_000_000
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    private func status(for error: SyncTransportError) -> SyncStatus {
        switch error {
        case .notAuthenticated:
            return .signedOut
        case .unavailable:
            return .unavailable
        case .conflict, .network, .invalidData, .retryExceeded, .other:
            return .failed
        }
    }

    private func persistState() {
        guard let state else { return }
        do {
            try stateStore.save(state)
        } catch {
            logger.error("Could not persist sync state: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func beginBackgroundTask() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "AssetLedgerCloudSync") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundTask()
            }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }
}
