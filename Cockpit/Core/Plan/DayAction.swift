import Foundation

/// The one main action "Heute" offers, by what is due at this time of day.
nonisolated enum DayActionKind: Sendable, Equatable {
    case resumeTraining
    case morningCheck
    case enterLoad
    case startTraining
    case eveningCheck

    /// - Parameters:
    ///   - hour: hours since the start of the logical day (may exceed 24 after midnight).
    ///   - morningAnswered: the morning check has been saved, even if incomplete.
    /// - Returns: `nil` when nothing is due.
    static func next(hour: Double, hasOpenTraining: Bool, morningAnswered: Bool, hasPendingLoad: Bool,
                     hasOpenSession: Bool, eveningAnswered: Bool) -> DayActionKind? {
        let isEvening = hour >= Double(CheckInPhase.eveningStartHour)
        if hasOpenTraining { return .resumeTraining }
        // In the evening a missed morning check no longer blocks the rest; it stays available in its row.
        if !morningAnswered, !isEvening { return .morningCheck }
        if hasPendingLoad { return .enterLoad }
        if hasOpenSession { return .startTraining }
        if isEvening, !eveningAnswered { return .eveningCheck }
        return nil
    }
}
