import Foundation
import Observation

/// Metadata of a plan file, read without interpreting the plan itself (see docs/plan-format.md).
nonisolated struct PlanFileInfo: Sendable, Equatable {
    let schemaVersion: Int
    /// `written_at` from the file, as written by the planning.
    let writtenAt: String?

    enum ValidationError: LocalizedError, Equatable {
        case notJSON
        case missingSchemaVersion
        case unsupportedSchemaVersion(Int)

        var errorDescription: String? {
            switch self {
            case .notJSON: "Die Datei ist kein gültiges JSON."
            case .missingSchemaVersion: "Keine Plan-Datei: schema_version fehlt."
            case .unsupportedSchemaVersion(let version):
                "Plan-Format \(version) ist neuer als diese App-Version (bis \(PlanFileInfo.supportedSchemaVersion)). Bitte die App aktualisieren."
            }
        }
    }

    /// Highest `schema_version` this app understands.
    static let supportedSchemaVersion = 1

    static func validate(_ data: Data) throws(ValidationError) -> PlanFileInfo {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw .notJSON }
        guard let version = object["schema_version"] as? Int else { throw .missingSchemaVersion }
        guard version <= supportedSchemaVersion else { throw .unsupportedSchemaVersion(version) }
        return PlanFileInfo(schemaVersion: version, writtenAt: object["written_at"] as? String)
    }
}

/// A plan file the user loaded, kept as a local copy so the plan is available offline.
nonisolated struct StoredPlan: Sendable, Equatable, Identifiable {
    let fileName: String
    let importedAt: Date
    let info: PlanFileInfo
    let size: Int

    var id: String { fileName }
}

/// Local copies of plan files. The planning cannot overwrite files in the cloud folder, so every plan
/// is a new file that the user loads once; the most recently loaded one is the current plan.
/// Earlier copies are kept as history.
@Observable
final class PlanStore {
    static let shared = PlanStore()

    private(set) var plans: [StoredPlan] = []
    private(set) var currentFileName: String?

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let currentKey = "plan.current"

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.directory = directory ?? URL.applicationSupportDirectory.appendingPathComponent("Plans", isDirectory: true)
        self.defaults = defaults
        currentFileName = defaults.string(forKey: currentKey)
        reload()
    }

    var current: StoredPlan? { plans.first { $0.fileName == currentFileName } }

    func data(of plan: StoredPlan) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent(plan.fileName))
    }

    /// Copies a picked file (security-scoped, possibly in a file provider such as Google Drive)
    /// into local storage and makes it the current plan. Invalid files are rejected and not stored.
    @discardableResult
    func importPlan(from url: URL, now: Date = .now) throws -> StoredPlan {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        var coordinationError: NSError?
        var data: Data?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
            do { data = try Data(contentsOf: target) } catch { readError = error }
        }
        if let error = coordinationError ?? readError { throw error }
        return try store(data ?? Data(), named: url.lastPathComponent, now: now)
    }

    /// Validates and stores plan data under its file name; a file with the same name is replaced.
    @discardableResult
    func store(_ data: Data, named name: String, now: Date = .now) throws -> StoredPlan {
        let info = try PlanFileInfo.validate(data)
        let fileName = Self.safeFileName(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(fileName)
        try data.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: target.path)

        defaults.set(fileName, forKey: currentKey)
        currentFileName = fileName
        reload()
        return plans.first { $0.fileName == fileName } ?? StoredPlan(fileName: fileName, importedAt: now, info: info, size: data.count)
    }

    func makeCurrent(_ plan: StoredPlan) {
        defaults.set(plan.fileName, forKey: currentKey)
        currentFileName = plan.fileName
    }

    /// Stored copies, most recently loaded first. Files that are no longer valid are skipped.
    private func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        plans = urls.compactMap { url -> StoredPlan? in
            guard let data = try? Data(contentsOf: url), let info = try? PlanFileInfo.validate(data) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return StoredPlan(fileName: url.lastPathComponent, importedAt: date, info: info, size: data.count)
        }
        .sorted { $0.importedAt > $1.importedAt }
    }

    /// Keeps the name readable but never lets it leave the plans directory.
    static func safeFileName(_ name: String) -> String {
        let base = (name as NSString).lastPathComponent
        let cleaned = base.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return "plan.json" }
        return cleaned.hasSuffix(".json") ? cleaned : cleaned + ".json"
    }
}
