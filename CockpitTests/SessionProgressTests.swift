import Foundation
import Testing
@testable import Cockpit

/// Sessions done on other days or split over several days. All content is synthetic.
struct SessionProgressTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func day(_ text: String) -> Date { PlanDate.day(text, calendar: berlin)! }

    private var week: PlanWeek {
        let json = """
        {
          "schema_version": 1,
          "weeks": [{ "label": "W1", "start": "2027-01-04", "sessions": [
            { "id": "a", "unit": "A", "title": "Beine", "planned_date": "2027-01-05", "items": [
              { "id": "a1", "exercise": "x", "core": true }, { "id": "a2", "exercise": "y", "core": true },
              { "id": "a3", "exercise": "z" }, { "id": "a4", "exercise": "w", "core": true, "status": "dropped" } ] },
            { "id": "c", "unit": "C", "title": "Oberkörper", "planned_date": "2027-01-07", "items": [
              { "id": "c1", "exercise": "x" }, { "id": "c2", "exercise": "y" } ] },
            { "id": "flex", "unit": "C", "title": "Flexibel", "priority": 2, "items": [ { "id": "f1", "exercise": "x" } ] },
            { "id": "late", "unit": "B", "title": "Später", "planned_date": "2027-01-09", "items": [ { "id": "l1", "exercise": "x" } ] },
            { "id": "spiel", "unit": "Spiel", "title": "Spiel", "planned_date": "2027-01-10" }
          ] }]
        }
        """
        return try! PlanDocument.decode(Data(json.utf8)).weeks[0]
    }

    private func row(_ session: String, _ item: String, on date: String, status: TrainingLogStatus = .asPlanned) -> TrainingLogRow {
        TrainingLogRow(day: day(date), unit: "A", sessionID: session, itemID: item, exerciseID: item, exerciseName: item,
                       measure: "kg", status: status, recordedAt: day(date))
    }

    @Test func progressCountsRequiredItemsAcrossDays() {
        let session = week.sessions[0]
        let partial = PlanEvaluation.progress(of: session, rows: [row("a", "a1", on: "2027-01-05")])
        #expect(partial == SessionProgress(entered: 1, total: 3, requiredOpen: 1))
        #expect(partial.isStarted && !partial.isComplete)

        // Second part on another day, optional item left out, skipped counts as entered.
        let split = PlanEvaluation.progress(of: session, rows: [row("a", "a1", on: "2027-01-05"),
                                                                 row("a", "a2", on: "2027-01-06", status: .skipped)])
        #expect(split.isComplete)
        #expect(split.entered == 2)

        // Without core items, all items are required.
        let c = week.sessions[1]
        #expect(!PlanEvaluation.progress(of: c, rows: [row("c", "c1", on: "2027-01-08")]).isComplete)
    }

    @Test func doneUsesEntriesBeforeSessionLogs() {
        let rows = [row("c", "c1", on: "2027-01-08")]
        // Session C was done a day late and only partly; its RPE log (unit C) must not complete the flexible C.
        let logs = [(day: day("2027-01-08"), unit: "C")]
        let done = PlanEvaluation.doneSessions(in: week, logs: logs, rows: rows, calendar: berlin)
        #expect(done.isEmpty)

        let complete = rows + [row("c", "c2", on: "2027-01-09")]
        #expect(PlanEvaluation.doneSessions(in: week, logs: logs, rows: complete, calendar: berlin) == ["c"])

        // Without entries the old rule still applies.
        #expect(PlanEvaluation.doneSessions(in: week, logs: [(day: day("2027-01-05"), unit: "A")], calendar: berlin) == ["a"])
    }

    @Test func openSessionsOrderStartedMissedFlexibleLater() {
        let rows = [row("c", "c1", on: "2027-01-06")]
        let open = PlanEvaluation.openSessions(in: week, day: day("2027-01-08"), done: [], rows: rows, calendar: berlin)
        // c started, a missed (Tue), flex, later B (Sat); the match has no exercises.
        #expect(open.map(\.id) == ["c", "a", "flex", "late"])

        // The session planned for the shown day is on the card itself, not in the list.
        let onTuesday = PlanEvaluation.openSessions(in: week, day: day("2027-01-05"), done: ["c"], rows: [], calendar: berlin)
        #expect(onTuesday.map(\.id) == ["flex", "late"])
    }
}
