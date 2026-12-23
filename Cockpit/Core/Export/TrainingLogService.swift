import Foundation
import Observation
import SwiftData

/// Writes `training_log.csv` into the file the user linked once, after every saved exercise.
/// Never replaces the file with fewer rows; linking takes over rows the store is missing (e.g. after a reinstall).
@Observable
final class TrainingLogService {
    static let shared = TrainingLogService()

    private(set) var linkedFileName: String?
    private(set) var lastExport: Date?
    private(set) var lastError: String?
    /// Result of the last restore, for the export screen.
    private(set) var lastRestore: String?

    @ObservationIgnored private let file = LinkedFile(key: "trainingLogBookmark")
    @ObservationIgnored private let lastExportKey = "trainingLogLastSuccess"
    @ObservationIgnored private var writer: CSVFileWriter!

    init() {
        linkedFileName = file.name
        let last = UserDefaults.standard.double(forKey: lastExportKey)
        lastExport = last > 0 ? Date(timeIntervalSince1970: last) : nil
        writer = CSVFileWriter(file: file) { [weak self] result, date in self?.finished(result, at: date) }
    }

    var isLinked: Bool { file.isLinked }

    // MARK: - Linking

    /// Links the file, takes over rows the store is missing, then writes the file.
    func link(_ url: URL, context: ModelContext) {
        do {
            linkedFileName = try file.link(url)
            lastError = nil
            Task {
                await restore(context: context)
                exportIfLinked(context: context)
            }
        } catch {
            lastError = "Datei konnte nicht verknüpft werden: \(error.localizedDescription)"
        }
    }

    func unlink() {
        file.unlink()
        linkedFileName = nil
        lastRestore = nil
    }

    // MARK: - Export

    /// Writes the log in the background. `allowedRemovals`: rows the user just deleted on purpose.
    func exportIfLinked(context: ModelContext, allowedRemovals: Int = 0) {
        guard isLinked else { return }
        writer.submit(TrainingLog.csv(Self.rows(context: context)), allowedRemovals: allowedRemovals)
    }

    private func finished(_ result: CSVWriteResult, at date: Date) {
        switch result {
        case .written:
            lastExport = date
            lastError = nil
            UserDefaults.standard.set(date.timeIntervalSince1970, forKey: lastExportKey)
        case .blocked(let existing, let new):
            lastError = ShrinkGuard.message(existing: existing, new: new)
        case .failed(let message):
            lastError = message
        }
    }

    /// Adds rows from the file that the store does not have (same day and item). Existing entries stay as they are.
    func restore(context: ModelContext) async {
        let file = self.file
        do {
            let data = try await Task.detached(priority: .userInitiated) { try file.read() }.value
            guard let data else { return }
            let rows = try TrainingLog.parse(String(decoding: data, as: UTF8.self))
            let added = Self.merge(rows, into: context)
            try context.save()
            lastRestore = added == 0 ? "Nichts zu übernehmen" : "\(added) Einträge aus der Datei übernommen"
        } catch {
            lastError = "Datei konnte nicht gelesen werden: \(error.localizedDescription)"
        }
    }

    /// The CSV as a temporary file, for sharing by hand.
    func temporaryFile(context: ModelContext) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(TrainingLog.fileName)
        try Data(TrainingLog.csv(Self.rows(context: context)).utf8).write(to: url, options: .atomic)
        return url
    }

    // MARK: - Store

    static func rows(context: ModelContext) -> [TrainingLogRow] {
        let logs = (try? context.fetch(FetchDescriptor<ExerciseLog>())) ?? []
        return sorted(logs).map(\.row)
    }

    static func sorted(_ logs: [ExerciseLog]) -> [ExerciseLog] {
        logs.sorted { ($0.day, $0.createdAt, $0.order) < ($1.day, $1.createdAt, $1.order) }
    }

    @discardableResult
    static func merge(_ rows: [TrainingLogRow], into context: ModelContext, calendar: Calendar = .current) -> Int {
        let existing = (try? context.fetch(FetchDescriptor<ExerciseLog>())) ?? []
        var keys = Set(existing.map { key(day: $0.day, itemID: $0.itemID) })
        var added = 0
        for (index, row) in rows.enumerated() {
            let day = LocalDay.start(of: row.day, calendar: calendar)
            let key = key(day: day, itemID: row.itemID)
            guard !keys.contains(key) else { continue }
            keys.insert(key)
            context.insert(ExerciseLog(row: row, day: day, order: index))
            added += 1
        }
        return added
    }

    private static func key(day: Date, itemID: String) -> String { "\(day.timeIntervalSince1970)|\(itemID)" }
}

extension ExerciseLog {
    convenience init(row: TrainingLogRow, day: Date, order: Int) {
        self.init(day: day, planUnit: row.unit, sessionID: row.sessionID, itemID: row.itemID, order: order,
                  exerciseID: row.exerciseID, exerciseName: row.exerciseName, measure: row.measure,
                  status: row.status, source: row.source, now: row.recordedAt)
        role = row.role
        category = row.category
        targetSets = row.targetSets
        targetReps = row.targetReps
        targetRIR = row.targetRIR
        targetValue = row.targetValue
        value = row.value
        reps = row.reps
        rirLastSet = row.rirLastSet
        setsDone = row.setsDone
        note = row.note
    }

    var row: TrainingLogRow {
        TrainingLogRow(day: day, unit: planUnit, sessionID: sessionID, itemID: itemID, exerciseID: exerciseID,
                       exerciseName: exerciseName, role: role, category: category, measure: measure,
                       targetSets: targetSets, targetReps: targetReps, targetRIR: targetRIR, targetValue: targetValue,
                       value: value, reps: reps, rirLastSet: rirLastSet, setsDone: setsDone, status: logStatus,
                       note: note, source: source, recordedAt: updatedAt)
    }
}
