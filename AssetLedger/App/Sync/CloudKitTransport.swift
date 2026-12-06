import Foundation
import CloudKit
import os

/// CloudKit transport for the single `LedgerDocument` record in the private
/// database. It is only instantiated when the CloudKit capability and the
/// `CLOUDKIT_ENABLED` compilation condition are present.
actor CloudKitTransport: SyncTransport {
    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID
    private var zoneReady = false
    private let logger = Logger(subsystem: "com.assetledger.ios", category: "cloud-sync")

    init(containerIdentifier: String = CloudSyncConfig.containerIdentifier) {
        let container = CKContainer(identifier: containerIdentifier)
        self.container = container
        self.database = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(
            zoneName: CloudSyncConfig.zoneName,
            ownerName: CKCurrentUserDefaultName
        )
    }

    private var recordID: CKRecord.ID {
        CKRecord.ID(recordName: CloudSyncConfig.recordName, zoneID: zoneID)
    }

    // MARK: - Account

    func accountStatus() async throws -> SyncAccountState {
        do {
            switch try await container.accountStatus() {
            case .available:
                return .available
            case .noAccount:
                return .noAccount
            case .restricted:
                return .restricted
            case .couldNotDetermine, .temporarilyUnavailable:
                return .unavailable
            @unknown default:
                return .unavailable
            }
        } catch {
            throw map(error)
        }
    }

    // MARK: - Fetch

    func fetch(knownRevision: String?) async throws -> SyncRemoteEnvelope? {
        do {
            try await ensureZone()
            let record: CKRecord
            do {
                record = try await database.record(for: recordID)
            } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
                return nil
            }

            let revision = record["revision"] as? String ?? ""
            let modifiedAt = (record["modifiedAt"] as? Date).map(SyncClock.now) ?? ""
            let deviceId = record["deviceId"] as? String ?? ""
            let envelope = SyncRemoteEnvelope(
                revision: revision,
                changeTag: record.recordChangeTag,
                modifiedAt: modifiedAt,
                deviceId: deviceId,
                document: nil
            )

            guard knownRevision != revision else { return envelope }

            guard let asset = record["payload"] as? CKAsset,
                  let fileURL = asset.fileURL else {
                throw SyncTransportError.invalidData
            }
            let data = try Data(contentsOf: fileURL)
            let document = try JSONDecoder().decode(SyncDocument.self, from: data)
            guard document.format == SyncDocument.currentFormat,
                  document.version <= SyncDocument.currentVersion else {
                throw SyncTransportError.invalidData
            }

            return SyncRemoteEnvelope(
                revision: revision.isEmpty ? document.revision : revision,
                changeTag: record.recordChangeTag,
                modifiedAt: modifiedAt.isEmpty ? document.modifiedAt : modifiedAt,
                deviceId: deviceId.isEmpty ? document.deviceId : deviceId,
                document: document
            )
        } catch {
            throw map(error)
        }
    }

    // MARK: - Upload

    func upload(_ document: SyncDocument, expectedChangeTag: String?) async throws -> SyncRemoteEnvelope {
        do {
            try await ensureZone()

            let record: CKRecord
            if let expectedChangeTag {
                let existing: CKRecord
                do {
                    existing = try await database.record(for: recordID)
                } catch let error as CKError where error.code == .unknownItem {
                    throw SyncTransportError.conflict
                }
                guard existing.recordChangeTag == expectedChangeTag else {
                    throw SyncTransportError.conflict
                }
                record = existing
            } else {
                record = CKRecord(recordType: CloudSyncConfig.recordType, recordID: recordID)
            }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let payload = try encoder.encode(document)
            let temporaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("asset-ledger-sync-\(UUID().uuidString).json")
            try payload.write(to: temporaryURL, options: .atomic)
            defer { try? FileManager.default.removeItem(at: temporaryURL) }

            record["payload"] = CKAsset(fileURL: temporaryURL)
            record["revision"] = document.revision
            record["modifiedAt"] = SyncClock.date(from: document.modifiedAt) ?? Date()
            record["deviceId"] = document.deviceId

            try await save(record)
            logger.info("Uploaded ledger document")

            return SyncRemoteEnvelope(
                revision: document.revision,
                changeTag: record.recordChangeTag,
                modifiedAt: document.modifiedAt,
                deviceId: document.deviceId,
                document: document
            )
        } catch {
            throw map(error)
        }
    }

    // MARK: - Zone and subscription

    private func ensureZone() async throws {
        guard !zoneReady else { return }
        do {
            _ = try await database.recordZone(for: zoneID)
            zoneReady = true
        } catch let error as CKError where error.code == .zoneNotFound {
            do {
                _ = try await database.save(CKRecordZone(zoneID: zoneID))
                zoneReady = true
            } catch let saveError as CKError where saveError.code == .serverRejectedRequest {
                // The zone was created by another device between fetch and save.
                zoneReady = true
            }
        }
    }

    func ensureSubscription() async {
        do {
            try await ensureZone()
            let subscription = CKRecordZoneSubscription(
                zoneID: zoneID,
                subscriptionID: CloudSyncConfig.subscriptionID
            )
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            subscription.notificationInfo = info
            _ = try await database.save(subscription)
            logger.info("CloudKit zone subscription is ready")
        } catch {
            // Push delivery is optional; foreground/launch sync still works.
            logger.warning("Could not register CloudKit subscription: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Save with optimistic concurrency

    private func save(_ record: CKRecord) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let operation = CKModifyRecordsOperation(recordsToSave: [record])
            operation.savePolicy = .ifServerRecordUnchanged
            operation.isAtomic = true
            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume()
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
            database.add(operation)
        }
    }

    // MARK: - Error mapping

    private func map(_ error: Error) -> SyncTransportError {
        if let syncError = error as? SyncTransportError { return syncError }
        guard let ckError = error as? CKError else {
            return .other(error.localizedDescription)
        }
        switch ckError.code {
        case .notAuthenticated:
            return .notAuthenticated
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return .network
        case .serverRecordChanged, .unknownItem:
            return .conflict
        case .zoneNotFound:
            return .unavailable
        case .invalidArguments, .badContainer, .badDatabase, .missingEntitlement:
            return .other(ckError.localizedDescription)
        default:
            return .unavailable
        }
    }
}
