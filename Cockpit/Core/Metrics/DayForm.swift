import Foundation

/// "Tagesform": how ready for training the morning signals look, in words, with the reasons listed.
/// Deliberately no single score (spec: an unvalidated score feigns precision). The rules are a first draft
/// and documented in docs/plan-format.md; orientation only, not a medical assessment.
nonisolated enum DayFormLevel: Int, Sendable, Comparable, CaseIterable {
    case ready = 0
    case normal = 1
    case easy = 2
    case rest = 3

    static func < (lhs: DayFormLevel, rhs: DayFormLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .ready: "Bereit"
        case .normal: "Normal"
        case .easy: "Eher locker"
        case .rest: "Schonen"
        }
    }
}

nonisolated enum SignalStrength: Int, Sendable, Comparable {
    case slight = 1
    case clear = 2

    static func < (lhs: SignalStrength, rhs: SignalStrength) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One morning signal that is off, e.g. "Energie 3 (sonst 5)".
nonisolated struct DaySignal: Sendable, Equatable, Identifiable {
    enum Kind: Sendable { case feeling, body, joint, load, illness }

    let id: String
    let text: String
    let strength: SignalStrength
    let kind: Kind
}

nonisolated struct DayForm: Sendable, Equatable {
    let level: DayFormLevel
    /// Signals that are off, strongest first.
    let signals: [DaySignal]
    /// Sum of the signal strengths (slight 1, clear 2).
    let points: Int
}

nonisolated enum DayFormCalculator {
    /// Days before today for the personal norm of the check-in answers.
    static let historyDays = 28
    static let minimumHistory = 7
    /// Feelings that must be answered today: a single answer must not read as "ready".
    static let minimumFeelings = 3
    /// Points from which the level drops (draft, see docs).
    static let normalFrom = 1
    static let easyFrom = 3
    static let restFrom = 6
    /// Load of the last 7 days against the 4 weeks before (same boundaries as the load zones).
    static let loadSlight = LoadZone.upperBound
    static let loadClear = LoadZone.highBound

    struct Feeling: Sendable {
        let id: String
        let title: String
        let higherIsBetter: Bool
    }

    static let feelings: [Feeling] = [
        Feeling(id: "sleep_quality", title: "Schlafqualität", higherIsBetter: true),
        Feeling(id: "energy", title: "Energie", higherIsBetter: true),
        Feeling(id: "training_motivation", title: "Lust auf Training", higherIsBetter: true),
        Feeling(id: "muscle_soreness_level", title: "Muskelkater", higherIsBetter: false),
        Feeling(id: "stress_level", title: "Stress", higherIsBetter: false),
    ]

    /// - Parameters:
    ///   - morning: integer answers of the morning check per day (1–7 scales, `illness` 0–2).
    ///   - body: assessments of sleep, resting HR and HRV against the personal norm.
    ///   - loadRatio: load of the last 7 days (up to yesterday) against the weekly mean of the last 28 days.
    /// - Returns: `nil` while today's morning check is missing or has fewer than `minimumFeelings` feelings.
    ///   Hard stops (ill, red light) show with any answer.
    static func assess(on day: Date, morning: [Date: [String: Int]], body: [MetricAssessment], knee: PainLight?,
                       shoulder: PainLight?, loadRatio: Double?, calendar: Calendar = .current) -> DayForm? {
        let day = LocalDay.start(of: day, calendar: calendar)
        guard let today = morning[day], !today.isEmpty else { return nil }

        var signals: [DaySignal] = []
        let history = (1...historyDays).compactMap { calendar.date(byAdding: .day, value: -$0, to: day) }.compactMap { morning[$0] }

        for feeling in feelings {
            guard let value = today[feeling.id] else { continue }
            let past = history.compactMap { $0[feeling.id] }
            if let signal = feelingSignal(feeling, value: value, history: past) { signals.append(signal) }
        }

        for assessment in body {
            if let signal = bodySignal(assessment) { signals.append(signal) }
        }

        for (name, light) in [("Knie", knee), ("Schulter", shoulder)] {
            switch light {
            case .yellow: signals.append(DaySignal(id: name, text: "\(name) Gelb", strength: .slight, kind: .joint))
            case .red: signals.append(DaySignal(id: name, text: "\(name) Rot", strength: .clear, kind: .joint))
            case .green, nil: break
            }
        }

        if let loadRatio, loadRatio > loadSlight {
            let percent = Int(((loadRatio - 1) * 100).rounded())
            signals.append(DaySignal(id: "load", text: "Last 7 Tage +\(percent) % über dem Schnitt",
                                     strength: loadRatio > loadClear ? .clear : .slight, kind: .load))
        }

        let illness = today["illness"] ?? 0
        if illness > 0 {
            signals.append(DaySignal(id: "illness", text: illness >= 2 ? "Krank" : "Leichte Krankheitszeichen",
                                     strength: illness >= 2 ? .clear : .slight, kind: .illness))
        }

        signals.sort { $0.strength > $1.strength }
        let points = signals.reduce(0) { $0 + $1.strength.rawValue }

        var level: DayFormLevel = switch points {
        case restFrom...: .rest
        case easyFrom...: .easy
        case normalFrom...: .normal
        default: .ready
        }
        // Hard stops regardless of the other signals and of missing answers.
        let isHardStop = illness >= 2 || knee == .red || shoulder == .red
        guard isHardStop || missingFeelings(in: today) == 0 else { return nil }
        if isHardStop { level = .rest }
        if illness == 1 { level = max(level, .easy) }

        return DayForm(level: level, signals: signals, points: points)
    }

    /// How many more feelings need an answer before the level shows.
    static func missingFeelings(in answers: [String: Int]) -> Int {
        max(minimumFeelings - feelings.filter { answers[$0.id] != nil }.count, 0)
    }

    /// Worse than the personal median by 2 points (slight) or 3 points (clear); the worst end of the scale
    /// is always at least slight. Without enough history only the worst two values count.
    static func feelingSignal(_ feeling: Feeling, value: Int, history: [Int]) -> DaySignal? {
        let worstEnd = feeling.higherIsBetter ? value <= 1 : value >= 7
        let nearWorst = feeling.higherIsBetter ? value <= 2 : value >= 6
        let strength: SignalStrength?
        var usual: Int?
        if history.count >= minimumHistory, let median = Statistics.median(history.map(Double.init)) {
            let worse = feeling.higherIsBetter ? median - Double(value) : Double(value) - median
            usual = Int(median.rounded())
            strength = worse >= 3 ? .clear : (worse >= 2 || worstEnd ? .slight : nil)
        } else {
            strength = worstEnd ? .clear : (nearWorst ? .slight : nil)
        }
        guard let strength else { return nil }
        let text = usual.map { "\(feeling.title) \(value) (sonst \($0))" } ?? "\(feeling.title) \(value)"
        return DaySignal(id: feeling.id, text: text, strength: strength, kind: .feeling)
    }

    /// Unfavourable deviation from the norm: slight → slight, clear → clear (same bands as the tiles).
    static func bodySignal(_ assessment: MetricAssessment) -> DaySignal? {
        guard case .available(let deviation) = assessment.status else { return nil }
        let strength: SignalStrength
        switch Impact(deviation, metric: assessment.metric) {
        case .caution: strength = .slight
        case .warning: strength = .clear
        case .good, .unknown: return nil
        }
        let text: String
        switch assessment.metric {
        case .sleep:
            text = "Schlaf \(hoursMinutes(deviation.value)) (\(signedHoursMinutes(deviation.difference)))"
        case .restingHR:
            text = "Ruhepuls \(Int(deviation.value.rounded())) (\(signed(deviation.difference)))"
        case .hrv, .zeppRMSSD:
            text = "HRV \(Int(deviation.value.rounded())) ms (\(signed(deviation.difference)))"
        }
        return DaySignal(id: assessment.metric.rawValue, text: text, strength: strength, kind: .body)
    }

    private static func hoursMinutes(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return "\(total / 60):" + String(format: "%02d", total % 60) + " h"
    }

    private static func signedHoursMinutes(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let sign = total < 0 ? "−" : "+"
        let value = abs(total)
        return value >= 60 ? "\(sign)\(value / 60):" + String(format: "%02d", value % 60) : "\(sign)\(value) min"
    }

    private static func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded < 0 ? "−\(abs(rounded))" : "+\(rounded)"
    }
}
