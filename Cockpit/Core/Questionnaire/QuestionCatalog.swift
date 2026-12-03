import Foundation

nonisolated enum CheckInPhase: String, Codable, CaseIterable, Sendable {
    case morning
    /// One quick question (energy at noon), usually answered right from the notification.
    case midday
    case evening

    var title: String {
        switch self {
        case .morning: "Morgen-Check"
        case .midday: "Mittag"
        case .evening: "Abend-Check"
        }
    }

    /// From this hour on the evening check is offered on the daily card.
    static let eveningStartHour = 17
    /// From this hour on the midday question is offered on the daily card.
    static let middayStartHour = 12
}

nonisolated enum QuestionKind: Sendable, Equatable {
    /// Integer scale, higher = better. Labels describe both ends.
    case scale(range: ClosedRange<Int>, low: String, high: String)
    /// Pain 0–10 (numeric rating scale), 0 = none.
    case pain
    /// Single choice, stored as the option index.
    case choice([String])
    /// Several options, stored as a sorted list of option indices.
    case multiChoice([String])
    case yesNo
    /// Decimal number, e.g. body weight.
    case number(unit: String, range: ClosedRange<Double>)
    /// Whole number, e.g. drinks: first "none" or "some", then a stepper starting at 1.
    case count(one: String, many: String, range: ClosedRange<Int>, noneLabel: String, someLabel: String)
    /// Clock time, stored as minutes since midnight.
    case time
}

/// When a follow-up question is shown.
nonisolated enum QuestionCondition: Sendable, Equatable {
    /// The yes/no question was answered with yes.
    case yes(String)
    /// The choice question was answered with something other than the given index.
    case choiceNot(String, Int)
    /// The count or scale question was answered with more than the given number.
    case countAbove(String, Int)

    var parentID: String {
        switch self {
        case .yes(let id), .choiceNot(let id, _), .countAbove(let id, _): id
        }
    }
}

nonisolated struct Question: Sendable, Identifiable, Equatable {
    /// Stable ID. Never change or reuse it; changes need a new catalog version (spec, section 5).
    let id: String
    let phase: CheckInPhase
    let section: String
    let title: String
    let kind: QuestionKind
    /// Optional questions do not count for "complete".
    var optional = false
    var shownIf: QuestionCondition?
    var hint: String?
}

/// The questions of the daily check-ins.
/// Changing IDs, scales or meanings requires `version + 1`; old answers keep their version and their IDs.
///
/// History:
/// - 1: first catalog.
/// - 2: evening knee (`pain_knee_*_evening`) replaced by knee in everyday life (`knee_daily_*`),
///      symptoms after illness, energy at noon (`energy_midday`, own phase).
/// - 3: evening: caffeine as number of drinks (`caffeine_drinks`, replaces `caffeine_today`),
///      symptom timing, knee red flags, long standing/sitting.
/// - 4: stress and muscle soreness labelled 1 = low, 7 = strong (`stress_level`, `muscle_soreness_level`,
///      replacing `stress` and `muscle_soreness`, whose labels said 7 = relaxed / none). The user had always
///      answered the old questions as 1 = low, 7 = strong, so older answers are taken over unchanged on read.
/// - 5: muscle soreness region (`muscle_soreness_region`), asked when soreness is above 1 (1 = none).
/// - 6: symptom timing with "tagsüber" (`symptoms_time_of_day`, replaces `symptoms_time`; old answers carried over).
nonisolated enum QuestionCatalog {
    static let version = 6

    /// Muscle soreness regions; the texts are also the export values.
    static let sorenessRegions = ["Beine", "Oberkörper", "Schulter", "Rücken", "Arme"]

    /// Knee red flags. Titles for the app; `redFlagExportKeys` (same order) for the export.
    static let redFlags = ["Wegknicken", "Instabil", "Schwellung", "Drehschmerz", "Blockade", "Kniescheibe", "Nachtschmerz"]
    static let redFlagExportKeys = ["wegknicken", "instabil", "schwellung", "drehschmerz", "blockade", "kniescheibe", "nachtschmerz"]

    /// Symptom timing; the option texts are also the export values.
    static let symptomTimes = ["keine", "morgens", "tagsüber", "ganztags"]

    /// Options of the retired `symptoms_time` (v3–v5), mapped to indices of `symptomTimes`.
    private static let legacySymptomTimes = [0: 0, 1: 1, 2: 3]

    static let painRegions: [(id: String, title: String)] = [
        ("knee_left", "Knie links"),
        ("knee_right", "Knie rechts"),
        ("shoulder_left", "Schulter links"),
        ("shoulder_right", "Schulter rechts"),
        ("back", "Rücken"),
        ("elbow", "Ellenbogen"),
    ]

    static let symptoms = ["Hals", "Schnupfen", "Husten", "Fieber", "Magen-Darm", "Gliederschmerzen"]

    static let questions: [Question] = morning + midday + evening

    static let morning: [Question] = [
        Question(id: "sleep_quality", phase: .morning, section: "Befinden", title: "Schlafqualität",
                 kind: .scale(range: 1...7, low: "sehr schlecht", high: "sehr gut")),
        Question(id: "energy", phase: .morning, section: "Befinden", title: "Energie",
                 kind: .scale(range: 1...7, low: "erschöpft", high: "voller Energie")),
        Question(id: "muscle_soreness_level", phase: .morning, section: "Befinden", title: "Muskelkater",
                 kind: .scale(range: 1...7, low: "keiner", high: "stark")),
        Question(id: "muscle_soreness_region", phase: .morning, section: "Befinden", title: "Muskelkater wo",
                 kind: .multiChoice(sorenessRegions), shownIf: .countAbove("muscle_soreness_level", 1)),
        Question(id: "stress_level", phase: .morning, section: "Befinden", title: "Stress",
                 kind: .scale(range: 1...7, low: "kein Stress", high: "sehr gestresst")),
        Question(id: "training_motivation", phase: .morning, section: "Befinden", title: "Lust auf Training",
                 kind: .scale(range: 1...7, low: "keine", high: "sehr groß")),
        Question(id: "illness", phase: .morning, section: "Befinden", title: "Krankheitszeichen",
                 kind: .choice(["keine", "leichte", "krank"])),
        Question(id: "symptoms", phase: .morning, section: "Befinden", title: "Symptome",
                 kind: .multiChoice(symptoms), shownIf: .choiceNot("illness", 0)),
    ] + painRegions.map { region in
        Question(id: "pain_\(region.id)_morning", phase: .morning, section: "Beschwerden morgens", title: region.title, kind: .pain)
    } + [
        Question(id: "hrv_rmssd_zepp", phase: .morning, section: "Messwerte", title: "HRV laut Zepp (RMSSD)",
                 kind: .number(unit: "ms", range: 5...250), optional: true,
                 hint: "Nicht vergleichbar mit der HRV aus Apple Health (SDNN)"),
        Question(id: "body_weight", phase: .morning, section: "Messwerte", title: "Körpergewicht",
                 kind: .number(unit: "kg", range: 30...200), optional: true),
    ]

    static let midday: [Question] = [
        Question(id: "energy_midday", phase: .midday, section: "Mittag", title: "Energie am Mittag",
                 kind: .scale(range: 1...5, low: "sehr müde", high: "hellwach")),
    ]

    static let evening: [Question] = [
        Question(id: "knee_daily_left", phase: .evening, section: "Knie im Alltag", title: "Knie links", kind: .pain,
                 hint: "Beim Gehen, Treppensteigen, Sitzen – ohne Training"),
        Question(id: "knee_daily_right", phase: .evening, section: "Knie im Alltag", title: "Knie rechts", kind: .pain),
        Question(id: "knee_red_flag", phase: .evening, section: "Knie im Alltag", title: "Warnzeichen am Knie heute",
                 kind: .yesNo, hint: "Wegknicken, Instabilität, Schwellung, Drehschmerz, Blockade, Kniescheibe, Nachtschmerz"),
        Question(id: "knee_red_flag_types", phase: .evening, section: "Knie im Alltag", title: "Welche Warnzeichen",
                 kind: .multiChoice(redFlags), shownIf: .yes("knee_red_flag")),
    ] + painRegions.filter { !$0.id.hasPrefix("knee") }.map { region in
        Question(id: "pain_\(region.id)_evening", phase: .evening, section: "Beschwerden abends", title: region.title, kind: .pain)
    } + [
        Question(id: "symptoms_time_of_day", phase: .evening, section: "Beschwerden abends", title: "Krankheitssymptome heute",
                 kind: .choice(symptomTimes), hint: "„tagsüber“ = erst nach dem Morgen aufgetreten"),
        Question(id: "long_static_posture", phase: .evening, section: "Alltag", title: "Lange gestanden oder gesessen",
                 kind: .yesNo, hint: "Mehr als 2 Stunden am Stück"),
        Question(id: "food_amount", phase: .evening, section: "Ernährung", title: "Gegessen",
                 kind: .choice(["zu wenig", "passt", "zu viel"])),
        Question(id: "protein_ok", phase: .evening, section: "Ernährung", title: "Genug Eiweiß", kind: .yesNo),
        Question(id: "caffeine_drinks", phase: .evening, section: "Ernährung", title: "Koffein-Getränke",
                 kind: .count(one: "Getränk", many: "Getränke", range: 0...15,
                              noneLabel: "Kein Koffein", someLabel: "Koffein getrunken"),
                 hint: "Kaffee, Espresso, Energy, Cola, schwarzer Tee: je 1"),
        Question(id: "last_caffeine_time", phase: .evening, section: "Ernährung", title: "Letztes Koffein um",
                 kind: .time, shownIf: .countAbove("caffeine_drinks", 0)),
        Question(id: "alcohol_drinks", phase: .evening, section: "Ernährung", title: "Alkohol",
                 kind: .count(one: "Drink", many: "Drinks", range: 0...20,
                              noneLabel: "Kein Alkohol", someLabel: "Alkohol getrunken")),
    ]

    /// IDs of earlier versions that are no longer asked. Their stored answers are kept as they are.
    static let retiredIDs: Set<String> = [
        "pain_knee_left_evening", "pain_knee_right_evening", "caffeine_today", "stress", "muscle_soreness",
        "symptoms_time",
    ]

    /// Answers of retired questions whose meaning lives on under a new ID.
    ///
    /// v1–v3 `stress` and `muscle_soreness` were labelled 7 = relaxed / none, but were always answered as
    /// 1 = low, 7 = strong, so the values are taken over unchanged. An earlier app version turned them around
    /// (8 − value) and may have saved that result when an old entry was re-saved: a new value that is exactly
    /// the turned-around old one is therefore replaced by the original. A new value set by hand is kept.
    static func upgraded(_ answers: [String: AnswerValue]) -> [String: AnswerValue] {
        var result = answers
        for (old, new) in [("stress", "stress_level"), ("muscle_soreness", "muscle_soreness_level")] {
            guard let original = answers[old]?.intValue, (1...7).contains(original) else { continue }
            if let current = answers[new]?.intValue, current != 8 - original { continue }
            result[new] = .int(original)
        }
        // v3–v5 symptom timing had no "tagsüber": carry the answer over to the new list.
        if result["symptoms_time_of_day"] == nil, let old = answers["symptoms_time"]?.intValue, let index = legacySymptomTimes[old] {
            result["symptoms_time_of_day"] = .int(index)
        }
        return result
    }

    /// Verbal anchors of the 0–10 pain scale.
    static func painLabel(_ value: Int) -> String {
        switch value {
        case ...0: "keine"
        case 1...3: "leicht"
        case 4...6: "mittel"
        case 7...9: "stark"
        default: "stärkste vorstellbar"
        }
    }

    /// Weekdays (Calendar: 1 = Sunday) on which weighing is suggested: Mon, Wed, Fri, Sun.
    static let weighInWeekdays: Set<Int> = [1, 2, 4, 6]

    static func questions(for phase: CheckInPhase) -> [Question] {
        questions.filter { $0.phase == phase }
    }

    static func question(_ id: String) -> Question? {
        questions.first { $0.id == id }
    }

    static func isVisible(_ question: Question, answers: [String: AnswerValue]) -> Bool {
        switch question.shownIf {
        case nil: true
        case .yes(let parent): answers[parent]?.boolValue == true
        case .choiceNot(let parent, let index): answers[parent]?.intValue.map { $0 != index } ?? false
        case .countAbove(let parent, let limit): answers[parent]?.intValue.map { $0 > limit } ?? false
        }
    }

    /// Answers of hidden follow-up questions are dropped, so a "no" never keeps a stale value.
    /// Answers to questions this catalog does not know (older versions) are kept unchanged.
    static func cleaned(_ answers: [String: AnswerValue], phase: CheckInPhase) -> [String: AnswerValue] {
        let hiddenIDs = Set(questions(for: phase).filter { !isVisible($0, answers: answers) }.map(\.id))
        return answers.filter { !hiddenIDs.contains($0.key) }
    }

    /// Visible, required questions without an answer.
    static func missing(_ answers: [String: AnswerValue], phase: CheckInPhase) -> [Question] {
        questions(for: phase).filter { !$0.optional && isVisible($0, answers: answers) && answers[$0.id] == nil }
    }
}
