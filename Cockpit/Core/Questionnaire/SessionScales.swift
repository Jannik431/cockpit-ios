import Foundation

/// Scales for logging a training session. Same versioning rules as `QuestionCatalog`.
///
/// History:
/// - 1: kind, duration, session RPE, handball match/practice, throwing volume.
/// - 2: knee pain during the session (left/right, 0–10), minutes played in a match.
/// - 3: unit from the training plan (`planUnit`); the session kind is derived from it.
/// - 4: shoulder (left/right) and elbow pain during the session, 0–10.
/// - 5: fixed plan units (A, B, C, C-Light, D, Handball, Spiel, Sonstiges); shoulder pain trigger.
nonisolated enum SessionScales {
    static let version = 5

    /// Units of the training plan, as fixed by the planning. Stored and exported as they are.
    static let planUnits = ["A", "B", "C", "C-Light", "D", "Handball", "Spiel", "Sonstiges"]

    /// Units of scales 3–4 that are no longer offered, mapped to the fixed set for the export.
    static let legacyPlanUnits = ["A-moderat": "A", "A_kurz": "A", "C-kurz": "C", "Plyo2": "Sonstiges"]

    /// The unit as the export expects it (one of `planUnits`).
    static func exportPlanUnit(_ unit: String) -> String {
        legacyPlanUnits[unit] ?? unit
    }

    /// What triggered shoulder pain; the texts are also the export values.
    static let shoulderTriggers = ["Bank", "Klimmzug", "Wurf", "Sonstiges"]

    /// "Gym · Einheit A", "Handball · Spiel".
    static func unitTitle(_ unit: String) -> String {
        switch unit {
        case "Spiel": "Handball · Spiel"
        case "Handball": "Handball · Training"
        case "Sonstiges": "Sonstiges"
        default: "Gym · Einheit \(unit)"
        }
    }

    static func kind(forPlanUnit unit: String) -> SessionKind {
        switch unit {
        case "Handball", "Spiel": .handball
        case "Sonstiges": .other
        default: .gym
        }
    }

    /// For sessions logged before plan units existed: best guess from kind and match flag, `nil` for gym (A–D unknown).
    static func planUnit(kind: SessionKind, isMatch: Bool?) -> String? {
        switch kind {
        case .handball: isMatch == true ? "Spiel" : "Handball"
        case .other: "Sonstiges"
        case .gym: nil
        }
    }

    /// Borg CR10 labels for session RPE (Foster): "How hard was the whole session?"
    static let rpeLabels: [Int: String] = [
        0: "Ruhe",
        1: "sehr, sehr leicht",
        2: "leicht",
        3: "moderat",
        4: "etwas schwer",
        5: "schwer",
        7: "sehr schwer",
        10: "maximal",
    ]

    static func rpeLabel(_ value: Int) -> String {
        rpeLabels[value] ?? (value == 6 ? "schwer bis sehr schwer" : "sehr schwer bis maximal")
    }

    /// Recommended: ask about 30 minutes after the session.
    static let rpeDelay: TimeInterval = 30 * 60

    /// Handball throwing volume, stored as index.
    static let throwVolumes = ["kaum", "wenig", "mittel", "viel"]

    /// Handball load band derived from session RPE (for the export): up to 4 light, 5–6 medium, from 7 hard.
    static func handballLoadBand(rpe: Int) -> String {
        switch rpe {
        case ...4: "leicht"
        case 5...6: "mittel"
        default: "hart"
        }
    }
}
