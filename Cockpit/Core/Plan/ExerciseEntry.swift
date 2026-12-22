import Foundation

/// Values of one exercise while it is being entered.
nonisolated struct ExerciseEntry: Sendable, Equatable {
    /// kg or contacts, depending on the measure.
    var value: Double?
    /// Reps (or seconds/metres) per set.
    var reps: [Int]
    var rir: Int?
}

/// Prefill and summaries for logging planned exercises.
nonisolated enum ExerciseEntryLogic {
    static let weightStep = 2.5

    /// The latest non-skipped entry of the same exercise and role before `day`.
    static func last(exerciseID: String, role: String?, before day: Date, in rows: [TrainingLogRow]) -> TrainingLogRow? {
        rows.filter { $0.exerciseID == exerciseID && $0.role == role && $0.day < day && $0.status != .skipped }
            .max { ($0.day, $0.recordedAt) < ($1.day, $1.recordedAt) }
    }

    /// Starting values: the plan first, then last time. Last time's reps and RIR only count at the same load.
    static func prefill(item: PlanItem, measure: PlanMeasure, last: TrainingLogRow?) -> ExerciseEntry {
        switch measure {
        case .check:
            return ExerciseEntry(value: nil, reps: [], rir: nil)
        case .contacts:
            return ExerciseEntry(value: item.target ?? last?.value, reps: [], rir: nil)
        case .s, .m:
            let sets = item.sets ?? last?.reps.count ?? 1
            let amount = item.target.map { Int($0.rounded()) } ?? item.reps?.max.map { Int($0) } ?? last?.reps.last ?? 0
            return ExerciseEntry(value: nil, reps: Array(repeating: amount, count: max(sets, 1)), rir: nil)
        case .kg, .reps, .band:
            let value: Double? = measure == .kg ? (item.target ?? last?.value) : nil
            let sets = max(item.sets ?? last?.reps.count ?? 1, 1)
            let sameLoad = last.map { $0.value == value } ?? false
            let reps: [Int]
            if sameLoad, let last, last.reps.count == sets {
                reps = last.reps
            } else {
                let planned = item.reps?.max ?? item.reps?.min
                reps = Array(repeating: planned.map { Int($0) } ?? last?.reps.last ?? 8, count: sets)
            }
            let rir = item.rir?.min.map { Int($0) } ?? (sameLoad ? last?.rirLastSet : nil)
            return ExerciseEntry(value: value, reps: reps, rir: rir)
        }
    }

    /// Short line for lists: "80 kg · 5/5/4 · RIR 2", "45/45 s", "60 Kontakte", "erledigt".
    static func summary(_ row: TrainingLogRow) -> String {
        if row.status == .skipped { return "entfallen" }
        let measure = PlanMeasure(rawValue: row.measure) ?? .kg
        var parts: [String] = []
        switch measure {
        case .check:
            parts.append("erledigt")
        case .contacts:
            if let value = row.value { parts.append("\(weight(value)) Kontakte") }
        case .s, .m:
            if !row.reps.isEmpty { parts.append(row.reps.map(String.init).joined(separator: "/") + (measure == .s ? " s" : " m")) }
        case .kg, .reps, .band:
            if measure == .kg, let value = row.value { parts.append("\(weight(value)) kg") }
            if !row.reps.isEmpty { parts.append(row.reps.map(String.init).joined(separator: "/")) }
            if let rir = row.rirLastSet { parts.append("RIR \(rir)") }
        }
        return parts.isEmpty ? row.status.title : parts.joined(separator: " · ")
    }

    /// "Nächstes Mal 82,5 kg (+2,5)" or "Nächstes Mal wieder 80 kg".
    static func adviceText(_ advice: ProgressionAdvice) -> String {
        switch advice {
        case .increase(let value, let step): "Nächstes Mal \(weight(value)) kg (+\(weight(step)))"
        case .hold(let value): "Nächstes Mal wieder \(weight(value)) kg"
        }
    }

    /// Up to two decimals, German: 82,5 · 81,25 · 80.
    static func weight(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "de_DE")))
    }

    /// Accepts "82,5" and "82.5".
    static func parseWeight(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value >= 0, value < 1000 else { return nil }
        return value
    }
}
