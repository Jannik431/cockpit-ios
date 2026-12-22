import Foundation

/// A training plan as written by the planning (docs/plan-format.md, schema version 1).
/// Read-only in the app. Unknown fields are ignored; optional fields may be missing.
nonisolated struct PlanDocument: Decodable, Sendable, Equatable {
    let schemaVersion: Int
    let writtenAt: String?
    let phase: PlanPhase?
    private let rulesRaw: [PlanRule]?
    private let exercisesRaw: [PlanExercise]?
    private let weeksRaw: [PlanWeek]?

    var rules: [PlanRule] { rulesRaw ?? [] }
    var exercises: [PlanExercise] { exercisesRaw ?? [] }
    var weeks: [PlanWeek] { weeksRaw ?? [] }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, writtenAt, phase
        case rulesRaw = "rules"
        case exercisesRaw = "exercises"
        case weeksRaw = "weeks"
    }

    static func decode(_ data: Data) throws -> PlanDocument {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PlanDocument.self, from: data)
    }

    func exercise(_ id: String) -> PlanExercise? {
        exercises.first { $0.id == id }
    }

    /// The week whose seven days contain `day`.
    func week(containing day: Date, calendar: Calendar = .current) -> PlanWeek? {
        let day = LocalDay.start(of: day, calendar: calendar)
        return weeks.first { week in
            guard let start = week.startDay(calendar: calendar),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { return false }
            return day >= start && day < end
        }
    }

    /// Sessions with `planned_date` on `day`, in plan order.
    func sessions(on day: Date, calendar: Calendar = .current) -> [PlanSession] {
        let day = LocalDay.start(of: day, calendar: calendar)
        return week(containing: day, calendar: calendar)?.sessions.filter { $0.plannedDay(calendar: calendar) == day } ?? []
    }

    /// Last day covered by the plan (end of the last week).
    func lastDay(calendar: Calendar = .current) -> Date? {
        weeks.compactMap { $0.startDay(calendar: calendar) }.max()
            .flatMap { calendar.date(byAdding: .day, value: 6, to: $0) }
    }
}

nonisolated struct PlanPhase: Decodable, Sendable, Equatable {
    let id: String?
    let title: String
    let from: String?
    let until: String?
    let note: String?
}

nonisolated struct PlanRule: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let text: String
    /// The rule applies when all conditions are met.
    let when: [PlanCondition]?
}

nonisolated struct PlanCondition: Decodable, Sendable, Equatable {
    let metric: String
    let min: Double?
    let max: Double?
}

nonisolated struct PlanExercise: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let category: String?
    let measure: String?
    let perSide: Bool?

    var measureKind: PlanMeasure { measure.flatMap(PlanMeasure.init(rawValue:)) ?? .kg }
}

nonisolated enum PlanMeasure: String, Sendable {
    case kg, reps, band, s, m, contacts, check
}

nonisolated struct PlanWeek: Decodable, Sendable, Equatable, Identifiable {
    let label: String
    let start: String
    let title: String?
    let note: String?
    private let sessionsRaw: [PlanSession]?

    var sessions: [PlanSession] { sessionsRaw ?? [] }
    var id: String { label + start }

    private enum CodingKeys: String, CodingKey {
        case label, start, title, note
        case sessionsRaw = "sessions"
    }

    func startDay(calendar: Calendar = .current) -> Date? { PlanDate.day(start, calendar: calendar) }
}

nonisolated struct PlanSession: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let unit: String
    let title: String
    let plannedDate: String?
    let suggestedDay: String?
    let priority: Int?
    let durationMin: Int?
    let note: String?
    private let itemsRaw: [PlanItem]?

    var items: [PlanItem] { itemsRaw ?? [] }

    private enum CodingKeys: String, CodingKey {
        case id, unit, title, plannedDate, suggestedDay, priority, durationMin, note
        case itemsRaw = "items"
    }

    func plannedDay(calendar: Calendar = .current) -> Date? { plannedDate.flatMap { PlanDate.day($0, calendar: calendar) } }
    var kind: SessionKind { SessionScales.kind(forPlanUnit: unit) }
}

nonisolated struct PlanRange: Decodable, Sendable, Equatable {
    let min: Double?
    let max: Double?
}

nonisolated struct PlanProgression: Decodable, Sendable, Equatable {
    let repsTop: Int?
    let rirMin: Double?
    let stepKg: Double?
}

nonisolated struct PlanItem: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let exercise: String
    let role: String?
    let core: Bool?
    let sets: Int?
    let reps: PlanRange?
    let target: Double?
    let rir: PlanRange?
    let tempo: String?
    let restS: Int?
    let superset: String?
    let progression: PlanProgression?
    let requires: [PlanCondition]?
    let alternative: String?
    let status: String?
    let note: String?

    var isCore: Bool { core ?? false }
    var isDropped: Bool { status == "dropped" }
}

/// `JJJJ-MM-TT` as a local calendar day.
nonisolated enum PlanDate {
    static func day(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            .map { calendar.startOfDay(for: $0) }
    }
}
