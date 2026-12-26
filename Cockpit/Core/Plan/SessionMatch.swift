import Foundation

/// Finds the plan unit a recorded session belongs to, so it does not have to be chosen by hand.
nonisolated enum SessionMatch {
    /// An exercise entered in the app.
    struct Entry: Sendable, Equatable {
        let unit: String
        let sessionID: String
        let enteredAt: Date
    }

    /// Why a unit was chosen, shown next to it.
    enum Source: Sendable, Equatable {
        /// Exercises were ticked off during the recording.
        case tracked
        /// Exercises were entered on the same day, but not during the recording.
        case trackedSameDay
        case plan
        /// Only the kind of the recording is known (handball).
        case kind
    }

    struct Result: Sendable, Equatable {
        let unit: String
        /// Session in the plan, if known.
        let sessionID: String?
        let source: Source
    }

    /// Sets are often ticked shortly before the watch starts or after it stops.
    static let tolerance: TimeInterval = 20 * 60

    /// - Parameters:
    ///   - entries: exercises entered for the day of the recording.
    ///   - loggedUnits: units of that day that already have a session log.
    ///   - planned: unit the plan expects next on that day for this kind.
    /// - Returns: `nil` if nothing points to a unit.
    static func match(kind: SessionKind, start: Date, end: Date, entries: [Entry], loggedUnits: [String],
                      planned: String?) -> Result? {
        // Handball is never a gym unit, even if a shoulder warm-up was entered around it.
        if kind != .handball {
            let during = entries.filter {
                $0.enteredAt >= start.addingTimeInterval(-tolerance) && $0.enteredAt <= end.addingTimeInterval(tolerance)
            }
            if let best = mostUsed(during) { return Result(unit: best.unit, sessionID: best.sessionID, source: .tracked) }
        }
        if kind == .gym, let best = mostUsed(entries.filter({ !loggedUnits.contains($0.unit) })) {
            return Result(unit: best.unit, sessionID: best.sessionID, source: .trackedSameDay)
        }
        if let planned { return Result(unit: planned, sessionID: nil, source: .plan) }
        return kind == .handball ? Result(unit: "Handball", sessionID: nil, source: .kind) : nil
    }

    /// The session with the most entries; the later one if two are equal.
    private static func mostUsed(_ entries: [Entry]) -> Entry? {
        let groups = Dictionary(grouping: entries, by: \.sessionID).values
        return groups.max { lhs, rhs in
            let left = lhs.map(\.enteredAt).max() ?? .distantPast, right = rhs.map(\.enteredAt).max() ?? .distantPast
            return (lhs.count, left) < (rhs.count, right)
        }?.first
    }
}
