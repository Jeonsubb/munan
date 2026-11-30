import CloudKit
import Foundation
import SwiftData

enum ReportCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case obstacle, elevatorBroken, restroomUnavailable, doorBlocked, other

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .obstacle: return "동선 장애물"
        case .elevatorBroken: return "엘리베이터 고장"
        case .restroomUnavailable: return "장애인 화장실 이용 불가"
        case .doorBlocked: return "출입문 닫힘 또는 좁음"
        case .other: return "기타"
        }
    }

    var symbolName: String {
        switch self {
        case .obstacle: return "exclamationmark.triangle"
        case .elevatorBroken: return "arrow.up.arrow.down.square"
        case .restroomUnavailable: return "toilet"
        case .doorBlocked: return "door.left.hand.closed"
        case .other: return "ellipsis.bubble"
        }
    }
}

struct Report: Identifiable, Hashable, Sendable {
    var id: String
    var venueID: String
    var placeID: String?
    var category: ReportCategory
    var text: String
    var photo: Data?
    var createdAt: Date
    /// 작성자가 아닌 사람이 "나도 확인함"을 누른 횟수(기기 내 저장에서는 이 기기에서 누른 횟수)
    var confirmations: Int
    var confirmedByMe: Bool
    var isMine: Bool

    var isConfirmed: Bool { confirmations > 0 }
}

struct ReportDraft: Sendable {
    var venueID: String
    var placeID: String?
    var category: ReportCategory
    var text: String
    var photo: Data?
}

enum ReportBackend: Sendable {
    /// CloudKit 공개 데이터베이스. 다른 사용자의 제보와 확인이 공유된다.
    case cloudKit
    /// 기기 내 저장. iCloud 계정이나 컨테이너 설정이 없을 때의 대체 수단이며 다른 사용자와 공유되지 않는다.
    case device
}

enum ReportError: Error {
    case notFound
    case cannotConfirmOwnReport
}

@MainActor
protocol ReportStore: AnyObject {
    var backend: ReportBackend { get }
    func list(venueID: String?) async throws -> [Report]
    func submit(_ draft: ReportDraft) async throws -> Report
    func confirm(reportID: String) async throws -> Report
}

enum ReportStoreFactory {
    /// CloudKit 컨테이너 ID가 설정되어 있을 때만 CloudKit을 쓴다.
    /// 컨테이너 권한(entitlement) 없이 CKContainer에 접근하면 앱이 종료되므로, 설정이 없으면 CloudKit 코드를 실행하지 않는다.
    @MainActor
    static func make(config: AppConfig, container: ModelContainer) -> any ReportStore {
        let local = DeviceReportStore(container: container)
        guard let containerID = config.cloudKitContainerID else { return local }
        return FallbackReportStore(primary: CloudKitReportStore(containerID: containerID), fallback: local)
    }
}

// MARK: - 기기 내 저장

@MainActor
final class DeviceReportStore: ReportStore {
    let backend = ReportBackend.device
    private let context: ModelContext

    init(container: ModelContainer) {
        context = ModelContext(container)
    }

    func list(venueID: String?) async throws -> [Report] {
        let descriptor = FetchDescriptor<LocalReport>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return try context.fetch(descriptor).filter { venueID == nil || $0.venueID == venueID }.map(Self.report(from:))
    }

    func submit(_ draft: ReportDraft) async throws -> Report {
        let row = LocalReport(id: UUID().uuidString, venueID: draft.venueID, placeID: draft.placeID,
                              categoryRaw: draft.category.rawValue, text: draft.text, photo: draft.photo,
                              createdAt: .now, confirmations: 0, confirmedByMe: false, isMine: true)
        context.insert(row)
        try context.save()
        return Self.report(from: row)
    }

    func confirm(reportID: String) async throws -> Report {
        var descriptor = FetchDescriptor<LocalReport>(predicate: #Predicate { $0.id == reportID })
        descriptor.fetchLimit = 1
        guard let row = try context.fetch(descriptor).first else { throw ReportError.notFound }
        if !row.confirmedByMe {
            row.confirmedByMe = true
            row.confirmations += 1
            try context.save()
        }
        return Self.report(from: row)
    }

    private static func report(from row: LocalReport) -> Report {
        Report(id: row.id, venueID: row.venueID, placeID: row.placeID,
               category: ReportCategory(rawValue: row.categoryRaw) ?? .other, text: row.text, photo: row.photo,
               createdAt: row.createdAt, confirmations: row.confirmations, confirmedByMe: row.confirmedByMe, isMine: row.isMine)
    }
}

// MARK: - CloudKit 공개 데이터베이스

/// 레코드 유형
/// - `Report`: venueID, placeID, category, text, photo(CKAsset)
/// - `ReportConfirmation`: report(참조). 공개 DB의 레코드는 작성자만 고칠 수 있으므로 확인은 별도 레코드로 남긴다.
///
/// 이 구현은 iCloud 컨테이너와 개발 팀 서명이 있어야 동작한다. 개발 환경에 계정이 없어 실제 CloudKit 서버로는 검증하지 못했다.
@MainActor
final class CloudKitReportStore: ReportStore {
    let backend = ReportBackend.cloudKit
    private let container: CKContainer
    private var database: CKDatabase { container.publicCloudDatabase }
    private var myRecordID: CKRecord.ID?

    init(containerID: String) {
        container = CKContainer(identifier: containerID)
    }

    private func currentUser() async throws -> CKRecord.ID {
        if let myRecordID { return myRecordID }
        let id = try await container.userRecordID()
        myRecordID = id
        return id
    }

    func list(venueID: String?) async throws -> [Report] {
        let me = try await currentUser()
        let predicate = venueID.map { NSPredicate(format: "venueID == %@", $0) } ?? NSPredicate(value: true)
        let query = CKQuery(recordType: "Report", predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let (matches, _) = try await database.records(matching: query, resultsLimit: 100)
        let records = matches.compactMap { try? $0.1.get() }
        var result: [Report] = []
        for record in records {
            let confirmations = try await confirmationRecords(for: record.recordID)
            result.append(Self.report(from: record, confirmations: confirmations, me: me))
        }
        return result
    }

    func submit(_ draft: ReportDraft) async throws -> Report {
        let me = try await currentUser()
        let record = CKRecord(recordType: "Report")
        record["venueID"] = draft.venueID
        record["placeID"] = draft.placeID
        record["category"] = draft.category.rawValue
        record["text"] = draft.text
        var temporaryURL: URL?
        if let photo = draft.photo {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
            try photo.write(to: url)
            record["photo"] = CKAsset(fileURL: url)
            temporaryURL = url
        }
        defer { if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) } }
        let saved = try await database.save(record)
        return Self.report(from: saved, confirmations: [], me: me, photoOverride: draft.photo)
    }

    func confirm(reportID: String) async throws -> Report {
        let me = try await currentUser()
        let recordID = CKRecord.ID(recordName: reportID)
        let record = try await database.record(for: recordID)
        if record.creatorUserRecordID == me { throw ReportError.cannotConfirmOwnReport }
        var confirmations = try await confirmationRecords(for: recordID)
        if !confirmations.contains(where: { $0.creatorUserRecordID == me }) {
            let confirmation = CKRecord(recordType: "ReportConfirmation")
            confirmation["report"] = CKRecord.Reference(recordID: recordID, action: .deleteSelf)
            confirmations.append(try await database.save(confirmation))
        }
        return Self.report(from: record, confirmations: confirmations, me: me)
    }

    private func confirmationRecords(for reportID: CKRecord.ID) async throws -> [CKRecord] {
        let reference = CKRecord.Reference(recordID: reportID, action: .none)
        let query = CKQuery(recordType: "ReportConfirmation", predicate: NSPredicate(format: "report == %@", reference))
        let (matches, _) = try await database.records(matching: query, resultsLimit: 200)
        return matches.compactMap { try? $0.1.get() }
    }

    private static func report(from record: CKRecord, confirmations: [CKRecord], me: CKRecord.ID, photoOverride: Data? = nil) -> Report {
        var photo = photoOverride
        if photo == nil, let asset = record["photo"] as? CKAsset, let url = asset.fileURL {
            photo = try? Data(contentsOf: url)
        }
        let isMine = record.creatorUserRecordID == nil || record.creatorUserRecordID == me
            || record.creatorUserRecordID?.recordName == CKCurrentUserDefaultName
        return Report(id: record.recordID.recordName, venueID: record["venueID"] as? String ?? "",
                      placeID: record["placeID"] as? String,
                      category: ReportCategory(rawValue: record["category"] as? String ?? "") ?? .other,
                      text: record["text"] as? String ?? "", photo: photo,
                      createdAt: record.creationDate ?? .now,
                      confirmations: confirmations.filter { $0.creatorUserRecordID != record.creatorUserRecordID }.count,
                      confirmedByMe: confirmations.contains { $0.creatorUserRecordID == me || $0.creatorUserRecordID?.recordName == CKCurrentUserDefaultName },
                      isMine: isMine)
    }
}

/// CloudKit 호출이 실패하면(계정 없음, 네트워크 오류 등) 기기 내 저장으로 대체한다.
@MainActor
final class FallbackReportStore: ReportStore {
    private let primary: any ReportStore
    private let fallback: any ReportStore
    private(set) var backend: ReportBackend

    init(primary: any ReportStore, fallback: any ReportStore) {
        self.primary = primary
        self.fallback = fallback
        backend = primary.backend
    }

    func list(venueID: String?) async throws -> [Report] {
        if backend == .cloudKit {
            do { return try await primary.list(venueID: venueID) } catch { backend = .device }
        }
        return try await fallback.list(venueID: venueID)
    }

    func submit(_ draft: ReportDraft) async throws -> Report {
        if backend == .cloudKit {
            do { return try await primary.submit(draft) } catch { backend = .device }
        }
        return try await fallback.submit(draft)
    }

    func confirm(reportID: String) async throws -> Report {
        if backend == .cloudKit {
            do { return try await primary.confirm(reportID: reportID) } catch ReportError.cannotConfirmOwnReport {
                throw ReportError.cannotConfirmOwnReport
            } catch { backend = .device }
        }
        return try await fallback.confirm(reportID: reportID)
    }
}
