import Foundation
import Testing
@testable import Cockpit

/// Training timer with pauses, rest changes and the summary. All content is synthetic.
@MainActor
struct WorkoutTrackerTests {
    private let plan: PlanDocument = PreviewData.plan(on: .now)
    private var legs: PlanSession { plan.weeks[0].sessions[0] }
    private var upper: PlanSession { plan.weeks[0].sessions[1] }

    private func tracker() -> WorkoutTracker {
        let key = "test.workouts.\(UUID().uuidString)"
        UserDefaults.standard.removeObject(forKey: key)
        return WorkoutTracker(storageKey: key)
    }

    @Test func switchingPausesAndResumingContinuesTheTime() {
        let tracker = tracker()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        tracker.start(legs, day: t0, now: t0)
        tracker.start(upper, day: t0, now: t0.addingTimeInterval(600))      // 10 min legs, then switch

        let pausedLegs = tracker.workout(for: legs.id)
        #expect(pausedLegs?.isRunning == false)
        #expect(pausedLegs?.elapsed(at: t0.addingTimeInterval(9999)) == 600)
        #expect(tracker.running?.sessionID == upper.id)

        tracker.start(legs, day: t0, now: t0.addingTimeInterval(900))       // back after 5 min upper body
        let resumed = tracker.workout(for: legs.id)
        #expect(resumed?.elapsed(at: t0.addingTimeInterval(960)) == 660)    // 600 + 60, no restart
        #expect(resumed?.timerStart == t0.addingTimeInterval(300))
        #expect(tracker.workout(for: upper.id)?.elapsed(at: t0.addingTimeInterval(5000)) == 300)

        let finished = tracker.finish(legs.id, now: t0.addingTimeInterval(1500))
        #expect(finished?.elapsed() == 1200)
        #expect(tracker.workouts.map(\.sessionID) == [upper.id])
    }

    @Test func restCanBeExtendedAndShortened() {
        let tracker = tracker()
        let t0 = Date.now
        tracker.start(legs, day: t0, now: t0)
        tracker.startRest(legs.id, seconds: 90, next: "Klimmzug", now: t0)
        tracker.extendRest(legs.id, by: 30, now: t0)
        #expect(tracker.workout(for: legs.id)?.restEndsAt == t0.addingTimeInterval(120))
        #expect(tracker.workout(for: legs.id)?.restSeconds == 120)
        tracker.extendRest(legs.id, by: -15, now: t0)
        #expect(tracker.workout(for: legs.id)?.restEndsAt == t0.addingTimeInterval(105))
        // Shortened below zero: the rest ends.
        tracker.extendRest(legs.id, by: -200, now: t0)
        #expect(tracker.workout(for: legs.id)?.restEndsAt == nil)
        tracker.finish(legs.id)
    }

    @Test func pausingClearsTheRest() {
        let tracker = tracker()
        let t0 = Date.now
        tracker.start(legs, day: t0, now: t0)
        tracker.startRest(legs.id, seconds: 90, next: nil, now: t0)
        tracker.pause(legs.id, now: t0.addingTimeInterval(30))
        let paused = tracker.workout(for: legs.id)
        #expect(paused?.restEndsAt == nil)
        #expect(paused?.timerStart == nil)
        #expect(paused?.elapsed(at: t0.addingTimeInterval(500)) == 30)
        tracker.finish(legs.id)
    }

    @Test func trainingsSurviveARestart() {
        let key = "test.workouts.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        WorkoutTracker(storageKey: key).start(legs, day: t0, now: t0)
        #expect(WorkoutTracker(storageKey: key).running?.sessionID == legs.id)
    }

    @Test func oldStoredTrainingCountsAsRunning() throws {
        let json = #"{"sessionID":"a","unit":"A","title":"Beine","day":0,"startedAt":100}"#
        let workout = try JSONDecoder().decode(ActiveWorkout.self, from: Data(json.utf8))
        #expect(workout.isRunning)
        #expect(workout.accumulated == 0)
        #expect(workout.timerStart == Date(timeIntervalSinceReferenceDate: 100))
    }

    @Test func summaryListsEveryExerciseOfTheDayWithVolumeAndBests() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let day = PlanDate.day("2027-01-05", calendar: calendar)!
        let before = calendar.date(byAdding: .day, value: -4, to: day)!
        func row(_ session: String, _ item: String, _ exercise: String, on date: Date, value: Double?, reps: [Int], rir: Int?,
                 role: String? = nil, status: TrainingLogStatus = .asPlanned, minute: Int = 0) -> TrainingLogRow {
            TrainingLogRow(day: date, unit: session == legs.id ? "A" : "C", sessionID: session, itemID: item, exerciseID: exercise,
                           exerciseName: exercise, role: role, measure: exercise == "warmup" ? "check" : "kg", value: value, reps: reps,
                           rirLastSet: rir, setsDone: exercise == "warmup" ? 1 : reps.count, status: status,
                           recordedAt: date.addingTimeInterval(Double(minute) * 60))
        }
        let rows = [
            row(legs.id, "w17-a-3", "trap_bar", on: before, value: 115, reps: [5, 5], rir: 1, role: "top"),   // earlier best 134,2
            row(legs.id, "w17-a-1", "warmup", on: day, value: nil, reps: [], rir: nil, minute: 1),
            row(legs.id, "w17-a-3", "trap_bar", on: day, value: 120, reps: [5, 5], rir: 1, role: "top", minute: 10),
            row(upper.id, "w17-c-9", "biceps", on: day, value: 30, reps: [10, 10], rir: 2, minute: 40),          // other session
            row(legs.id, "w17-a-6", "nordic", on: day, value: nil, reps: [], rir: nil, status: .skipped, minute: 50),
        ]
        var workout = ActiveWorkout(sessionID: legs.id, unit: "A", title: legs.title, day: day, startedAt: day)
        workout.accumulated = 3000
        workout.runningSince = nil

        let summary = WorkoutSummary.make(session: legs, plan: plan, rows: rows, day: day, workout: workout,
                                          totalDuration: 3600, coveredByWatch: false, calendar: calendar)
        #expect(summary.exercises.map(\.name) == ["warmup", "trap_bar · Top-Set", "biceps", "nordic"])
        #expect(summary.units == ["A", "C"])
        #expect(summary.doneCount == 3)
        #expect(summary.sets == 1 + 2 + 2)
        #expect(summary.volumeKg == 120 * 10 + 30 * 20)
        #expect(summary.exercises[1].isBest)          // 140 > 134,2 from four days before
        #expect(!summary.exercises[2].isBest)         // no earlier entry: no best claimed
        #expect(summary.exercises[3].skipped)
        #expect(summary.totalDuration == 3600 && summary.sessionDuration == 3000)
        #expect(summary.needsManualLoad)

        let afterwards = WorkoutSummary.make(session: legs, plan: plan, rows: rows, day: day, workout: nil,
                                             totalDuration: nil, coveredByWatch: true, calendar: calendar)
        #expect(!afterwards.needsManualLoad && afterwards.sessionDuration == nil)
    }

    @Test func dayTimeAddsFinishedAndOpenTrainings() {
        let tracker = tracker()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let day = LocalDay.start(of: t0)
        tracker.start(legs, day: day, now: t0)
        tracker.start(upper, day: day, now: t0.addingTimeInterval(1200))      // legs paused after 20 min
        tracker.finish(upper.id, now: t0.addingTimeInterval(1800))            // upper 10 min, finished
        #expect(tracker.trainingTime(on: day, now: t0.addingTimeInterval(5000)) == 1800)
        tracker.finish(legs.id, now: t0.addingTimeInterval(5000))
        #expect(tracker.trainingTime(on: day) == 1800)
    }

    @Test func durationFormats() {
        #expect(WorkoutFormat.duration(24 * 60 + 13) == "24:13")
        #expect(WorkoutFormat.duration(3723) == "1:02:03")
        #expect(WorkoutFormat.minutes(3000) == "50 min")
        #expect(WorkoutFormat.minutes(3900) == "1 h 5 min")
    }
}
