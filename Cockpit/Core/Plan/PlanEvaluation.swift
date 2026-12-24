import Foundation

/// Metrics a plan condition can refer to (docs/plan-format.md). Unknown metrics are ignored.
nonisolated enum PlanMetric: String, CaseIterable, Sendable {
    case kneeMorning = "knee_morning"
    case shoulderMorning = "shoulder_morning"
    case elbowMorning = "elbow_morning"
    case backMorning = "back_morning"
    case soreness
    case kneeLight = "knee_light"
    case shoulderLight = "shoulder_light"
}

/// Morning values of one day, the input for conditions. Left/right are combined to the higher value.
nonisolated struct MorningPain: Sendable, Equatable {
    var knee: Int?
    var shoulder: Int?
    var elbow: Int?
    var back: Int?
    var soreness: Int?
}

/// Traffic light for a joint, computed by the app (docs/plan-format.md): 0 = green, 1 = yellow, 2 = red.
/// Orientation only, not a medical assessment.
nonisolated enum PainLight: Int, Sendable, Comparable {
    case green = 0
    case yellow = 1
    case red = 2

    static func < (lhs: PainLight, rhs: PainLight) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Knee light.
    /// - Parameters:
    ///   - morning: highest knee value of the morning check per day (0–10).
    ///   - session: highest knee pain during sessions per day (0–10).
    /// - Returns: `nil` without a morning value for `day`.
    static func knee(on day: Date, morning: [Date: Int], session: [Date: Int], calendar: Calendar = .current) -> PainLight? {
        guard let days = Days(day, calendar: calendar), let today = morning[days.today] else { return nil }
        let previous = morning[days.yesterday]
        let earlier = morning[days.dayBefore]

        if today > 5 { return .red }
        // "Pain longer than 48 h", approximated: three mornings in a row at 4 or more.
        if today >= 4, let previous, previous >= 4, let earlier, earlier >= 4 { return .red }
        if today >= 4 { return .yellow }
        if let underLoad = session[days.yesterday], underLoad >= 4 { return .yellow }
        if today >= 3, let previous, let earlier, earlier < previous, previous < today { return .yellow }
        return .green
    }

    /// Shoulder light.
    /// - Parameters:
    ///   - morning: highest shoulder value of the morning check per day (0–10).
    ///   - session: highest shoulder pain during sessions per day (0–10).
    ///   - throwVolume: highest throwing volume per day (index of `SessionScales.throwVolumes`, 3 = viel).
    /// - Returns: `nil` without a morning value for `day`.
    static func shoulder(on day: Date, morning: [Date: Int], session: [Date: Int], throwVolume: [Date: Int],
                         calendar: Calendar = .current) -> PainLight? {
        guard let days = Days(day, calendar: calendar), let today = morning[days.today] else { return nil }
        if today > 5 { return .red }
        if today >= 4, let previous = morning[days.yesterday], previous >= 4,
           let earlier = morning[days.dayBefore], earlier >= 4 { return .red }
        // From 3 on, the plan's shoulder rules apply anyway.
        if today >= 3 { return .yellow }
        if let underLoad = session[days.yesterday], underLoad >= 4 { return .yellow }
        if let volume = throwVolume[days.yesterday], volume >= highThrowVolume, today >= 2 { return .yellow }
        return .green
    }

    /// "viel" in `SessionScales.throwVolumes`.
    static let highThrowVolume = 3

    private struct Days {
        let today: Date
        let yesterday: Date
        let dayBefore: Date

        init?(_ day: Date, calendar: Calendar) {
            today = LocalDay.start(of: day, calendar: calendar)
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                  let dayBefore = calendar.date(byAdding: .day, value: -2, to: today) else { return nil }
            self.yesterday = yesterday
            self.dayBefore = dayBefore
        }
    }
}

/// Values of all `PlanMetric`s for one day; missing values are absent.
nonisolated struct PlanReadiness: Sendable, Equatable {
    var values: [PlanMetric: Double] = [:]

    var kneeLight: PainLight? { values[.kneeLight].flatMap { PainLight(rawValue: Int($0)) } }
    var shoulderLight: PainLight? { values[.shoulderLight].flatMap { PainLight(rawValue: Int($0)) } }

    static func make(on day: Date, morning: [Date: MorningPain], sessionKnee: [Date: Int], sessionShoulder: [Date: Int] = [:],
                     throwVolume: [Date: Int] = [:], calendar: Calendar = .current) -> PlanReadiness {
        let day = LocalDay.start(of: day, calendar: calendar)
        var readiness = PlanReadiness()
        if let pain = morning[day] {
            readiness.values[.kneeMorning] = pain.knee.map(Double.init)
            readiness.values[.shoulderMorning] = pain.shoulder.map(Double.init)
            readiness.values[.elbowMorning] = pain.elbow.map(Double.init)
            readiness.values[.backMorning] = pain.back.map(Double.init)
            readiness.values[.soreness] = pain.soreness.map(Double.init)
        }
        let knee = morning.compactMapValues(\.knee)
        if let light = PainLight.knee(on: day, morning: knee, session: sessionKnee, calendar: calendar) {
            readiness.values[.kneeLight] = Double(light.rawValue)
        }
        let shoulder = morning.compactMapValues(\.shoulder)
        if let light = PainLight.shoulder(on: day, morning: shoulder, session: sessionShoulder, throwVolume: throwVolume,
                                          calendar: calendar) {
            readiness.values[.shoulderLight] = Double(light.rawValue)
        }
        return readiness
    }
}

nonisolated enum ConditionState: Sendable, Equatable {
    /// All known conditions are met.
    case met
    /// At least one condition is not met.
    case violated
    /// No condition is violated, but a value is missing (e.g. the morning check is still open).
    case open
}

nonisolated enum PlanEvaluation {
    static func state(of conditions: [PlanCondition]?, readiness: PlanReadiness) -> ConditionState {
        var missing = false
        for condition in conditions ?? [] {
            guard let metric = PlanMetric(rawValue: condition.metric) else { continue }
            guard let value = readiness.values[metric] else {
                missing = true
                continue
            }
            if let min = condition.min, value < min { return .violated }
            if let max = condition.max, value > max { return .violated }
        }
        return missing ? .open : .met
    }

    /// Rules whose `when` conditions are all met. Rules without conditions are general notes and not returned.
    static func activeRules(_ plan: PlanDocument, readiness: PlanReadiness) -> [PlanRule] {
        plan.rules.filter { rule in
            guard let when = rule.when, !when.isEmpty else { return false }
            return state(of: when, readiness: readiness) == .met
        }
    }

    /// Plan unit to preselect when logging a session of `kind` (`nil` = any kind) on `day`: the planned session
    /// of that kind on the day that has not been logged yet, by priority, then plan order.
    static func suggestedUnit(on day: Date, kind: SessionKind?, plan: PlanDocument?, loggedUnits: [String],
                              calendar: Calendar = .current) -> String? {
        guard let plan else { return nil }
        var remaining = loggedUnits
        let candidates = plan.sessions(on: day, calendar: calendar).filter { session in
            if let kind, session.kind != kind { return false }
            if let index = remaining.firstIndex(of: session.unit) {
                remaining.remove(at: index)
                return false
            }
            return true
        }
        return candidates.min { ($0.priority ?? .max) < ($1.priority ?? .max) }?.unit
    }

    /// Which sessions of a week count as done. A session with entered exercises is done when its required
    /// exercises are all entered (on any day, so split sessions work). Otherwise, as before, a session log with
    /// its unit counts: a dated session on that day, an undated one anywhere in the week if not used by another.
    static func doneSessions(in week: PlanWeek, logs: [(day: Date, unit: String)], rows: [TrainingLogRow] = [],
                             calendar: Calendar = .current) -> Set<String> {
        guard let start = week.startDay(calendar: calendar),
              let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
        var available = logs.filter { $0.day >= start && $0.day < end }
        var done: Set<String> = []
        var remaining: [PlanSession] = []

        for session in week.sessions {
            let sessionRows = rows.filter { $0.sessionID == session.id }
            guard !sessionRows.isEmpty else {
                remaining.append(session)
                continue
            }
            if progress(of: session, rows: sessionRows).isComplete { done.insert(session.id) }
            // Its session log (RPE) must not mark another session with the same unit as done.
            let days = Set(sessionRows.map { LocalDay.start(of: $0.day, calendar: calendar) })
            if let index = available.firstIndex(where: { $0.unit == session.unit && days.contains($0.day) }) {
                available.remove(at: index)
            }
        }
        for session in remaining where session.plannedDay(calendar: calendar) != nil {
            let day = session.plannedDay(calendar: calendar)
            if let index = available.firstIndex(where: { $0.day == day && $0.unit == session.unit }) {
                available.remove(at: index)
                done.insert(session.id)
            }
        }
        for session in remaining where session.plannedDay(calendar: calendar) == nil {
            if let index = available.firstIndex(where: { $0.unit == session.unit }) {
                available.remove(at: index)
                done.insert(session.id)
            }
        }
        return done
    }

    /// Entered vs. planned exercises of a session; `rows` may span several days.
    static func progress(of session: PlanSession, rows: [TrainingLogRow]) -> SessionProgress {
        let items = session.items.filter { !$0.isDropped }
        let entered = Set(rows.filter { $0.sessionID == session.id }.map(\.itemID))
        let required = items.contains(where: \.isCore) ? items.filter(\.isCore) : items
        return SessionProgress(
            entered: items.filter { entered.contains($0.id) }.count,
            total: items.count,
            requiredOpen: required.filter { !entered.contains($0.id) }.count
        )
    }

    /// Sessions of the week still to do, apart from those planned for `day`: started ones first, then missed,
    /// then flexible ones by priority, then later ones. Only sessions with exercises.
    static func openSessions(in week: PlanWeek, day: Date, done: Set<String>, rows: [TrainingLogRow],
                             calendar: Calendar = .current) -> [PlanSession] {
        let day = LocalDay.start(of: day, calendar: calendar)
        let open = week.sessions.filter { session in
            !session.items.isEmpty && !done.contains(session.id) && session.plannedDay(calendar: calendar) != day
        }
        func rank(_ session: PlanSession) -> (Int, Date, Int) {
            let planned = session.plannedDay(calendar: calendar)
            let started = rows.contains { $0.sessionID == session.id }
            let group = started ? 0 : planned.map { $0 < day ? 1 : 3 } ?? 2
            return (group, planned ?? .distantPast, session.priority ?? .max)
        }
        return open.sorted { rank($0) < rank($1) }
    }
}

/// Short German description of a planned exercise, e.g. "2 × 3–5 · 138 kg · RIR 1–2 · Pause 3 min".
nonisolated struct SessionProgress: Sendable, Equatable {
    let entered: Int
    let total: Int
    /// Required exercises (core, or all if none is marked core) without an entry.
    let requiredOpen: Int

    var isStarted: Bool { entered > 0 }
    var isComplete: Bool { total > 0 && requiredOpen == 0 }
}

nonisolated enum PlanFormat {
    /// "Top-Set", "Back-off", …; `nil` for items without a role.
    static func roleTitle(_ role: String?) -> String? {
        switch role {
        case "top": "Top-Set"
        case "backoff": "Back-off"
        case "volume": "Volumen"
        case "warmup": "Aufwärmen"
        default: nil
        }
    }

    static func detail(_ item: PlanItem, exercise: PlanExercise?) -> String {
        let measure = exercise?.measureKind ?? .kg
        let perSide = exercise?.perSide == true
        var parts: [String] = []

        let reps = item.reps.map(range)
        switch measure {
        case .s, .m:
            let unit = measure == .s ? "s" : "m"
            let amount = item.target.map { "\(number($0)) \(unit)" } ?? reps.map { "\($0) \(unit)" }
            parts.append([item.sets.map { "\($0) ×" }, amount].compactMap { $0 }.joined(separator: " "))
        case .contacts:
            if let target = item.target { parts.append("\(number(target)) Kontakte") }
        case .check:
            if let sets = item.sets, sets > 1 { parts.append("\(sets) Runden") }
        case .kg, .reps, .band:
            if let sets = item.sets, let reps {
                parts.append("\(sets) × \(reps)\(perSide ? "/Seite" : "")")
            } else if let sets = item.sets, sets > 1 {
                parts.append("\(sets) Sätze")
            }
            if measure == .kg, let target = item.target { parts.append("\(number(target)) kg") }
            if measure == .band { parts.append("Band") }
        }

        if let rir = item.rir { parts.append("RIR \(range(rir))") }
        if let tempo = item.tempo { parts.append(tempo.contains("-") && !tempo.contains(" ") ? "Tempo \(tempo)" : tempo) }
        if let rest = item.restS { parts.append("Pause \(restText(rest))") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func range(_ range: PlanRange) -> String {
        switch (range.min, range.max) {
        case let (min?, max?) where min == max: number(min)
        case let (min?, max?): "\(number(min))–\(number(max))"
        case let (min?, nil): "\(number(min))+"
        case let (nil, max?): "bis \(number(max))"
        case (nil, nil): ""
        }
    }

    static func restText(_ seconds: Int) -> String {
        guard seconds >= 60 else { return "\(seconds) s" }
        let minutes = Double(seconds) / 60
        return "\(number(minutes)) min"
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE")))
    }
}
