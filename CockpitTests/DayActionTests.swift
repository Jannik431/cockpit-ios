import Testing
@testable import Cockpit

/// Which main action "Heute" offers.
struct DayActionTests {
    private func next(hour: Double, training: Bool = false, morning: Bool = true, load: Bool = false, session: Bool = false,
                      evening: Bool = false) -> DayActionKind? {
        DayActionKind.next(hour: hour, hasOpenTraining: training, morningAnswered: morning, hasPendingLoad: load,
                           hasOpenSession: session, eveningAnswered: evening)
    }

    @Test func startedTrainingComesFirst() {
        #expect(next(hour: 8, training: true, morning: false, load: true, session: true) == .resumeTraining)
    }

    @Test func dayRunsFromMorningCheckToEveningCheck() {
        #expect(next(hour: 7, morning: false, session: true) == .morningCheck)
        #expect(next(hour: 10, load: true, session: true) == .enterLoad)
        #expect(next(hour: 10, session: true) == .startTraining)
        #expect(next(hour: 12) == nil)                         // nothing due at noon on a free day
        #expect(next(hour: 17) == .eveningCheck)
        #expect(next(hour: 25) == .eveningCheck)               // after midnight, still the same logical day
        #expect(next(hour: 21, evening: true) == nil)
    }

    @Test func missedMorningCheckDoesNotBlockTheEvening() {
        #expect(next(hour: 18, morning: false, session: true) == .startTraining)
        #expect(next(hour: 18, morning: false) == .eveningCheck)
    }

    @MainActor @Test func dayFormFillsMoreSegmentsTheFitter() {
        #expect([DayFormLevel.ready, .normal, .easy, .rest].map(\.segments) == [4, 3, 2, 1])
    }
}
