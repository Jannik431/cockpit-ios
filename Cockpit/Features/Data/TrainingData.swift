import Foundation

/// A Health session (possibly merged from several workouts) or a manual log, with its RPE log if any.
struct TrainingRow: Identifiable {
    let suggested: SuggestedSession?
    let log: CompletedSession?

    var id: String { suggested.map { "\($0.start.timeIntervalSince1970)" } ?? log?.id.uuidString ?? "" }
    var kind: SessionKind { log?.sessionKind ?? suggested?.kind ?? .other }
    var start: Date { suggested?.start ?? log?.start ?? .distantPast }
    var end: Date { suggested?.end ?? log?.end ?? .distantPast }
    var minutes: Double { log.map { Double($0.durationMin) } ?? suggested?.activeMinutes ?? 0 }
    var workoutIDs: [UUID] { suggested?.workoutIDs ?? log?.workoutIDs ?? [] }
}

/// Shared derivations from stored workouts, session logs and check-ins. Hidden workouts are left out everywhere.
enum TrainingData {
    static func rows(on day: Date, workouts: [HealthWorkout], logs: [CompletedSession]) -> [TrainingRow] {
        let dayLogs = logs.filter { $0.day == day }
        let visible = workouts.filter { $0.day == day && !$0.isHidden }
        let suggested = WorkoutGrouping.sessions(from: visible.map(\.info))
        let fromHealth = suggested.map { session in TrainingRow(suggested: session, log: dayLogs.first { $0.matches(session) }) }
        let manual = dayLogs.filter { $0.workoutIDs.isEmpty }.map { TrainingRow(suggested: nil, log: $0) }
        return (fromHealth + manual).sorted { $0.start < $1.start }
    }

    /// All sessions for load monitoring: logged ones with their load, unlogged Health sessions as unrated.
    static func loadEntries(workouts: [HealthWorkout], logs: [CompletedSession]) -> [LoadEntry] {
        let hidden = Set(workouts.filter(\.isHidden).map(\.healthID))
        let visibleLogs = logs.filter { $0.workoutIDs.isEmpty || !Set($0.workoutIDs).isSubset(of: hidden) }
        var entries = visibleLogs.map { LoadEntry(day: $0.day, kind: $0.sessionKind, load: $0.load,
                                                       throwVolume: $0.throwVolume, minutes: $0.durationMin) }

        let suggested = WorkoutGrouping.sessions(from: workouts.filter { !$0.isHidden }.map(\.info))
        for session in suggested where !visibleLogs.contains(where: { $0.matches(session) }) {
            entries.append(LoadEntry(day: LocalDay.start(of: session.start), kind: session.kind, load: nil,
                                     minutes: Int(session.activeMinutes.rounded())))
        }
        return entries
    }

    /// Highest knee pain per day (0–10), from the morning check (left/right) and from session logs.
    /// Days without any knee answer are absent, never 0.
    static func kneePain(entries: [QuestionnaireEntry], sessions: [CompletedSession]) -> [Date: KneeDay] {
        var result: [Date: KneeDay] = [:]
        for entry in entries where entry.phase == CheckInPhase.morning.rawValue {
            let values = ["pain_knee_left_morning", "pain_knee_right_morning"].compactMap { entry.answers[$0]?.intValue }
            if let max = values.max() { result[entry.day, default: KneeDay()].morning = max }
        }
        for session in sessions {
            let values = [session.kneePainLeft, session.kneePainRight].compactMap { $0 }
            guard let max = values.max() else { continue }
            let current = result[session.day]?.underLoad
            result[session.day, default: KneeDay()].underLoad = Swift.max(current ?? max, max)
        }
        return result
    }

    /// Morning values and session knee pain around `day`, as input for plan conditions and the knee light.
    static func planReadiness(on day: Date, entries: [QuestionnaireEntry], sessions: [CompletedSession],
                              calendar: Calendar = .current) -> PlanReadiness {
        let first = calendar.date(byAdding: .day, value: -3, to: day) ?? day
        var morning: [Date: MorningPain] = [:]
        for entry in entries where entry.phase == CheckInPhase.morning.rawValue && entry.day >= first && entry.day <= day {
            let answers = entry.answers
            func highest(_ ids: String...) -> Int? { ids.compactMap { answers[$0]?.intValue }.max() }
            morning[entry.day] = MorningPain(
                knee: highest("pain_knee_left_morning", "pain_knee_right_morning"),
                shoulder: highest("pain_shoulder_left_morning", "pain_shoulder_right_morning"),
                elbow: highest("pain_elbow_morning"),
                back: highest("pain_back_morning"),
                soreness: highest("muscle_soreness_level")
            )
        }
        var sessionKnee: [Date: Int] = [:]
        var sessionShoulder: [Date: Int] = [:]
        var throwVolume: [Date: Int] = [:]
        func keepHighest(_ value: Int?, in values: inout [Date: Int], on day: Date) {
            guard let value else { return }
            values[day] = max(values[day] ?? value, value)
        }
        for session in sessions where session.day >= first && session.day <= day {
            keepHighest([session.kneePainLeft, session.kneePainRight].compactMap { $0 }.max(), in: &sessionKnee, on: session.day)
            keepHighest([session.shoulderPainLeft, session.shoulderPainRight].compactMap { $0 }.max(), in: &sessionShoulder,
                        on: session.day)
            keepHighest(session.throwVolume, in: &throwVolume, on: session.day)
        }
        return PlanReadiness.make(on: day, morning: morning, sessionKnee: sessionKnee, sessionShoulder: sessionShoulder,
                                  throwVolume: throwVolume, calendar: calendar)
    }

    /// Logged plan units per day, to mark planned sessions as done.
    static func loggedUnits(_ sessions: [CompletedSession]) -> [(day: Date, unit: String)] {
        sessions.compactMap { session in session.effectivePlanUnit.map { (session.day, SessionScales.exportPlanUnit($0)) } }
    }

    static func weightPoints(from entries: [QuestionnaireEntry]) -> [WeightPoint] {
        entries.compactMap { entry in
            guard entry.phase == CheckInPhase.morning.rawValue, let kg = entry.answers["body_weight"]?.doubleValue else { return nil }
            return WeightPoint(day: entry.day, kg: kg)
        }
        .sorted { $0.day < $1.day }
    }
}

nonisolated struct KneeDay: Sendable, Equatable {
    var morning: Int?
    var underLoad: Int?

    var highest: Int? { [morning, underLoad].compactMap { $0 }.max() }
}
