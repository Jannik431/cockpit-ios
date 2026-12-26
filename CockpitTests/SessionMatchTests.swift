import Foundation
import Testing
@testable import Cockpit

/// Assigning a watch recording to a plan unit. Times are synthetic.
struct SessionMatchTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var end: Date { start.addingTimeInterval(3600) }

    private func entry(_ unit: String, _ session: String, minute: Double) -> SessionMatch.Entry {
        SessionMatch.Entry(unit: unit, sessionID: session, enteredAt: start.addingTimeInterval(minute * 60))
    }

    private func match(_ entries: [SessionMatch.Entry], kind: SessionKind = .gym, logged: [String] = [], planned: String? = nil) -> SessionMatch.Result? {
        SessionMatch.match(kind: kind, start: start, end: end, entries: entries, loggedUnits: logged, planned: planned)
    }

    @Test func trainingDuringTheRecordingWinsOverThePlan() {
        let result = match([entry("C", "w1-u2", minute: 10), entry("C", "w1-u2", minute: 30)], planned: "A")
        #expect(result == .init(unit: "C", sessionID: "w1-u2", source: .tracked))
        // A set ticked just after stopping the watch still belongs to it.
        #expect(match([entry("B", "b", minute: 75)])?.source == .tracked)
        #expect(match([entry("B", "b", minute: 95)])?.source == .trackedSameDay)
    }

    @Test func mostExercisesDecideWhenTwoSessionsWereMixed() {
        let entries = [entry("A", "a", minute: 5), entry("A", "a", minute: 20), entry("C", "c", minute: 50)]
        #expect(match(entries)?.unit == "A")
        #expect(match([entry("A", "a", minute: 5), entry("C", "c", minute: 50)])?.unit == "C")   // equal: the later one
    }

    @Test func sameDayEntriesCountOnlyForUnitsWithoutALog() {
        let morning = entry("A", "a", minute: -300)
        #expect(match([morning])?.source == .trackedSameDay)
        #expect(match([morning], logged: ["A"], planned: "B") == .init(unit: "B", sessionID: nil, source: .plan))
    }

    @Test func handballIsNeverAGymUnit() {
        let warmUp = entry("B", "b", minute: -5)
        #expect(match([warmUp], kind: .handball, planned: "Spiel")?.unit == "Spiel")
        #expect(match([warmUp], kind: .handball) == .init(unit: "Handball", sessionID: nil, source: .kind))
    }

    @Test func unknownStaysUnknown() {
        #expect(match([]) == nil)
        #expect(match([entry("A", "a", minute: -300)], kind: .other) == nil)
        // The watch called it something else, but exercises were ticked meanwhile.
        #expect(match([entry("A", "a", minute: 15)], kind: .other)?.unit == "A")
    }
}
