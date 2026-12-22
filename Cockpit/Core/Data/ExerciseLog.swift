import Foundation
import SwiftData

/// Actual values of one planned exercise in one session, as entered in the gym: one load, reps per set,
/// RIR of the last set (docs/plan-format.md, `training_log.csv`). Not re-importable from Health: handle with care.
/// Added in schema V6.
@Model
final class ExerciseLog {
    var id: UUID
    var day: Date
    /// Plan unit of the session (A, B, …), as exported.
    var planUnit: String
    /// `sessions[].id` and `items[].id` from the plan file.
    var sessionID: String
    var itemID: String
    /// Position in the session, for sorting.
    var order: Int
    var exerciseID: String
    var exerciseName: String
    var role: String?
    var category: String?
    /// `PlanMeasure` raw value.
    var measure: String

    // Copy of the plan at the time of entry, so the log stays readable without the plan file.
    var targetSets: Int?
    var targetReps: String?
    var targetRIR: String?
    var targetValue: Double?

    /// Load in kg, seconds, metres or contacts, depending on `measure`; `nil` for reps-only and check.
    var value: Double?
    /// Reps (or seconds/metres) per set.
    var reps: [Int]
    var rirLastSet: Int?
    var setsDone: Int?
    /// `TrainingLogStatus` raw value.
    var status: String
    var note: String?
    /// "app" or "import".
    var source: String
    var createdAt: Date
    var updatedAt: Date

    init(day: Date, planUnit: String, sessionID: String, itemID: String, order: Int, exerciseID: String,
         exerciseName: String, measure: String, status: TrainingLogStatus, source: String = "app", now: Date = .now) {
        self.id = UUID()
        self.day = day
        self.planUnit = planUnit
        self.sessionID = sessionID
        self.itemID = itemID
        self.order = order
        self.exerciseID = exerciseID
        self.exerciseName = exerciseName
        self.measure = measure
        self.reps = []
        self.status = status.rawValue
        self.source = source
        self.createdAt = now
        self.updatedAt = now
    }

    var logStatus: TrainingLogStatus { TrainingLogStatus(rawValue: status) ?? .adjusted }
}
