import Foundation
import SwiftData
import Testing
@testable import Cockpit

/// All values here are synthetic.
struct TrainingLogTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func day(_ text: String) -> Date { PlanDate.day(text, calendar: berlin)! }

    private func item(_ json: String) throws -> PlanItem {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PlanItem.self, from: Data(json.utf8))
    }

    private var topSet: PlanItem {
        get throws {
            try item("""
            { "id": "w1-a-1", "exercise": "trap_bar", "role": "top", "sets": 2, "reps": { "min": 3, "max": 5 },
              "target": 100, "rir": { "min": 1, "max": 2 }, "progression": { "reps_top": 5, "rir_min": 1, "step_kg": 2.5 } }
            """)
        }
    }

    private func row(_ date: String, value: Double? = 100, reps: [Int] = [5, 5], rir: Int? = 1,
                     status: TrainingLogStatus = .asPlanned, note: String? = nil, role: String? = "top") -> TrainingLogRow {
        TrainingLogRow(day: day(date), unit: "A", sessionID: "w1-a", itemID: "w1-a-1", exerciseID: "trap_bar",
                       exerciseName: "Trap Bar", role: role, category: "leg", measure: "kg", targetSets: 2,
                       targetReps: "3-5", targetRIR: "1-2", targetValue: 100, value: value, reps: reps, rirLastSet: rir,
                       setsDone: reps.count, status: status, note: note,
                       recordedAt: berlin.date(byAdding: .hour, value: 18, to: day(date))!)
    }

    // MARK: Calculations

    @Test func e1rmMatchesPlanFormula() {
        #expect(TrainingLog.e1rm(value: 100, reps: [5, 5], rir: 1, measure: "kg") == 120)
        #expect(TrainingLog.e1rm(value: 92.5, reps: [6, 6, 5], rir: 2, measure: "kg") == 114.1)
        #expect(TrainingLog.e1rm(value: 100, reps: [5], rir: nil, measure: "kg") == nil)
        #expect(TrainingLog.e1rm(value: nil, reps: [5], rir: 1, measure: "kg") == nil)
        #expect(TrainingLog.e1rm(value: 45, reps: [45], rir: 1, measure: "s") == nil)
    }

    @Test func statusComparesWithPlan() throws {
        let item = try topSet
        #expect(TrainingLog.status(value: 100, reps: [5, 4], rir: 1, item: item, measure: .kg) == .asPlanned)
        #expect(TrainingLog.status(value: 102.5, reps: [5, 4], rir: 1, item: item, measure: .kg) == .adjusted)
        #expect(TrainingLog.status(value: 100, reps: [5, 4, 3], rir: 1, item: item, measure: .kg) == .adjusted)
        #expect(TrainingLog.status(value: 100, reps: [5, 2], rir: 1, item: item, measure: .kg) == .adjusted)
        #expect(TrainingLog.status(value: 100, reps: [5, 5], rir: 3, item: item, measure: .kg) == .adjusted)
        // Missing RIR is not a deviation.
        #expect(TrainingLog.status(value: 100, reps: [5, 5], rir: nil, item: item, measure: .kg) == .asPlanned)
    }

    @Test func adviceFollowsProgressionRule() throws {
        let progression = try topSet.progression
        #expect(TrainingLog.advice(progression: progression, value: 100, reps: [5, 5], rir: 1, targetSets: 2) == .increase(to: 102.5, step: 2.5))
        #expect(TrainingLog.advice(progression: progression, value: 100, reps: [5, 4], rir: 2, targetSets: 2) == .hold(at: 100))
        #expect(TrainingLog.advice(progression: progression, value: 100, reps: [5, 5], rir: 0, targetSets: 2) == .hold(at: 100))
        #expect(TrainingLog.advice(progression: progression, value: 100, reps: [5], rir: 2, targetSets: 2) == .hold(at: 100))
        #expect(TrainingLog.advice(progression: progression, value: 100, reps: [5, 5], rir: nil, targetSets: 2) == .hold(at: 100))
        #expect(TrainingLog.advice(progression: nil, value: 100, reps: [5, 5], rir: 1, targetSets: 2) == nil)
        #expect(ExerciseEntryLogic.adviceText(.increase(to: 102.5, step: 2.5)) == "Nächstes Mal 102,5 kg (+2,5)")
    }

    // MARK: CSV

    @Test func csvMatchesDocumentedFormat() {
        let csv = TrainingLog.csv([row("2027-01-04")], calendar: berlin)
        let lines = csv.split(separator: "\n").map(String.init)
        #expect(lines.first == TrainingLog.columns.joined(separator: ","))
        #expect(lines[1] == "2027-01-04,A,w1-a,w1-a-1,trap_bar,Trap Bar,top,leg,kg,2,3-5,1-2,100,100,5|5,1,2,wie_geplant,,120,app,2027-01-04T18:00:00+01:00,1")
    }

    @Test func missingValuesStayEmpty() {
        let skipped = row("2027-01-04", value: nil, reps: [], rir: nil, status: .skipped, note: "Knie, laut Plan")
        let line = TrainingLog.csv([skipped], calendar: berlin).split(separator: "\n")[1]
        #expect(line.contains(",kg,2,3-5,1-2,100,,,,0,entfallen,\"Knie, laut Plan\",,app,"))
    }

    @Test func csvRoundTrips() throws {
        let rows = [row("2027-01-04", note: "Zeile 1\n\"zitiert\", mit Komma"), row("2027-01-07", value: 102.5, reps: [5, 4], rir: 2, status: .adjusted)]
        let parsed = try TrainingLog.parse(TrainingLog.csv(rows, calendar: berlin), calendar: berlin)
        #expect(parsed == rows)
    }

    @Test func parseIgnoresUnknownColumnsAndRejectsMissing() throws {
        let text = "datum,einheit,session_id,item_id,uebung_id,status,neu\n2027-01-04,A,s,i,trap_bar,angepasst,x\n,,,,,,\n"
        let rows = try TrainingLog.parse(text, calendar: berlin)
        #expect(rows.count == 1)
        #expect(rows.first?.status == .adjusted)
        #expect(rows.first?.value == nil)
        #expect(rows.first?.source == "import")
        #expect(throws: TrainingLog.ParseError.self) { try TrainingLog.parse("datum,einheit\n2027-01-04,A\n") }
    }

    @Test func shrinkGuardBlocksFewerRows() {
        let two = TrainingLog.csv([row("2027-01-04"), row("2027-01-07")], calendar: berlin)
        let one = TrainingLog.csv([row("2027-01-04", note: "mit\nZeilenumbruch")], calendar: berlin)
        #expect(ShrinkGuard.dataRows(two) == 2)
        #expect(ShrinkGuard.dataRows(one) == 1)
        #expect(ShrinkGuard.allows(existing: nil, new: one))
        #expect(ShrinkGuard.allows(existing: one, new: two))
        #expect(!ShrinkGuard.allows(existing: two, new: one))
        #expect(ShrinkGuard.allows(existing: two, new: one, allowedRemovals: 1))
        #expect(ShrinkGuard.allows(existing: TrainingLog.columns.joined(separator: ",") + "\n", new: one))
    }

    // MARK: Entry

    @Test func lastSkipsOtherRolesSkippedAndSameDay() {
        let rows = [
            row("2027-01-04", value: 95),
            row("2027-01-07", value: 100),
            row("2027-01-08", value: 80, role: "backoff"),
            row("2027-01-09", value: nil, reps: [], rir: nil, status: .skipped),
            row("2027-01-11", value: 105),
        ]
        let last = ExerciseEntryLogic.last(exerciseID: "trap_bar", role: "top", before: day("2027-01-11"), in: rows)
        #expect(last?.value == 100)
    }

    @Test func prefillUsesPlanThenLastTime() throws {
        let item = try topSet
        // Same load as last time: last reps and plan RIR.
        let same = ExerciseEntryLogic.prefill(item: item, measure: .kg, last: row("2027-01-04", value: 100, reps: [5, 4], rir: 2))
        #expect(same == ExerciseEntry(value: 100, reps: [5, 4], rir: 1))
        // Different load: plan reps.
        let other = ExerciseEntryLogic.prefill(item: item, measure: .kg, last: row("2027-01-04", value: 97.5, reps: [5, 4], rir: 2))
        #expect(other == ExerciseEntry(value: 100, reps: [5, 5], rir: 1))

        let noTarget = try self.item(#"{ "id": "x", "exercise": "row", "sets": 3, "reps": { "min": 8, "max": 10 } }"#)
        let fromLast = ExerciseEntryLogic.prefill(item: noTarget, measure: .kg, last: row("2027-01-04", value: 60, reps: [10, 9, 9], rir: 2))
        #expect(fromLast == ExerciseEntry(value: 60, reps: [10, 9, 9], rir: 2))

        let hold = try self.item(#"{ "id": "y", "exercise": "wall_sit", "sets": 3, "target": 45 }"#)
        #expect(ExerciseEntryLogic.prefill(item: hold, measure: .s, last: nil) == ExerciseEntry(value: nil, reps: [45, 45, 45], rir: nil))
    }

    @Test func summaryAndWeightParsing() {
        #expect(ExerciseEntryLogic.summary(row("2027-01-04", value: 82.5, reps: [5, 5, 4], rir: 2)) == "82,5 kg · 5/5/4 · RIR 2")
        #expect(ExerciseEntryLogic.summary(row("2027-01-04", value: nil, reps: [], rir: nil, status: .skipped)) == "entfallen")
        #expect(ExerciseEntryLogic.parseWeight("82,5") == 82.5)
        #expect(ExerciseEntryLogic.parseWeight(" 80 ") == 80)
        #expect(ExerciseEntryLogic.parseWeight("abc") == nil)
        #expect(TrainingLog.range(PlanRange(min: 3, max: 5)) == "3-5")
        #expect(TrainingLog.range(PlanRange(min: 2, max: 2)) == "2")
    }

    // MARK: Store

    @MainActor @Test func mergeAddsOnlyMissingRows() throws {
        let schema = Persistence.currentSchema
        let container = try ModelContainer(for: schema, migrationPlan: CockpitMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = container.mainContext
        let first = row("2027-01-04")
        context.insert(ExerciseLog(row: first, day: first.day, order: 0))
        try context.save()

        let added = TrainingLogService.merge([first, row("2027-01-07")], into: context, calendar: berlin)
        #expect(added == 1)
        let rows = TrainingLogService.rows(context: context)
        #expect(rows.map(\.day) == [day("2027-01-04"), day("2027-01-07")])
        #expect(rows.last?.e1rm == 120)
    }
}

/// The shrink check on a real (temporary) linked file.
struct LinkedFileTests {
    @Test func writeBlocksShrinkingAndUsesKnownRows() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("linked-\(UUID().uuidString).csv")
        try Data("a,b\n1,2\n3,4\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = LinkedFile(key: "test.linked.\(UUID().uuidString)")
        defer { file.unlink() }
        try file.link(url)
        #expect(file.knownRows == nil)

        // Unknown count: the file is read, one row would be lost.
        #expect(file.writeCSV("a,b\n1,2\n") == .blocked(existing: 2, new: 1))
        #expect(file.writeCSV("a,b\n1,2\n", allowedRemovals: 1) == .written)
        #expect(file.knownRows == 1)
        #expect(try String(contentsOf: url, encoding: .utf8) == "a,b\n1,2\n")

        #expect(file.writeCSV("a,b\n") == .blocked(existing: 1, new: 0))
        #expect(file.writeCSV("a,b\n1,2\n5,6\n") == .written)
        #expect(file.knownRows == 2)
    }
}
