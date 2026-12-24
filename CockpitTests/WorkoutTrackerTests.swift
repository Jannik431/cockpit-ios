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

    @Test func summaryCountsEntriesSetsVolumeAndIncreases() {
        let day = LocalDay.logicalToday(.now)
        func row(_ item: String, _ exercise: String, value: Double?, reps: [Int], rir: Int?, status: TrainingLogStatus = .asPlanned) -> TrainingLogRow {
            TrainingLogRow(day: day, unit: "A", sessionID: legs.id, itemID: item, exerciseID: exercise, exerciseName: exercise,
                           measure: exercise == "warmup" ? "check" : "kg", value: value, reps: reps, rirLastSet: rir,
                           setsDone: exercise == "warmup" ? 1 : reps.count, status: status, recordedAt: day)
        }
        let rows = [
            row("w17-a-1", "warmup", value: nil, reps: [], rir: nil),
            row("w17-a-3", "trap_bar", value: 120, reps: [5, 5], rir: 1),      // top of range at RIR 1
            row("w17-a-4", "pullup", value: 90, reps: [6, 5, 5], rir: 2),
        ]
        var workout = ActiveWorkout(sessionID: legs.id, unit: "A", title: legs.title, day: day, startedAt: .now)
        workout.accumulated = 3000
        workout.runningSince = nil

        let summary = WorkoutSummary.make(session: legs, plan: plan, rows: rows, workout: workout, coveredByWatch: false)
        #expect(summary.entered == 3)
        #expect(summary.sets == 6)
        #expect(summary.volumeKg == 120 * 10 + 90 * 16)
        #expect(summary.duration == 3000)
        #expect(summary.needsManualLoad)
        #expect(summary.increases.isEmpty)   // the synthetic plan has no progression rules

        let watched = WorkoutSummary.make(session: legs, plan: plan, rows: rows, workout: workout, coveredByWatch: true)
        #expect(!watched.needsManualLoad)
        let afterwards = WorkoutSummary.make(session: legs, plan: plan, rows: rows, workout: nil, coveredByWatch: true)
        #expect(!afterwards.needsManualLoad && afterwards.duration == nil)
    }

    @Test func durationFormats() {
        #expect(WorkoutFormat.duration(24 * 60 + 13) == "24:13")
        #expect(WorkoutFormat.duration(3723) == "1:02:03")
        #expect(WorkoutFormat.minutes(3000) == "50 min")
        #expect(WorkoutFormat.minutes(3900) == "1 h 5 min")
    }
}
