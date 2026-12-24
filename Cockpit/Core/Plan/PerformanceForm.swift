import Foundation

/// "Leistungsform": what the bar says. e1RM of today against recent sessions and the best value,
/// and per main lift the latest e1RM as a share of the best with its trend. Orientation only.
nonisolated enum PerformanceForm {
    /// Sessions of the same exercise and role that form the "usual" value.
    static let recentCount = 3
    /// Change of the mean of the last two entries against the two before that counts as a trend.
    static let trendThreshold = 0.02
    /// Lifts shown in the overview.
    static let liftLimit = 6
    /// Only lifts trained in this period appear in the overview.
    static let activeDays = 56

    /// Today's e1RM of one exercise against its history.
    struct Comparison: Sendable, Equatable {
        /// Today relative to the mean of the last `recentCount` entries, e.g. 0.03 = +3 %; `nil` without history.
        let vsRecent: Double?
        /// Higher than every earlier entry (needs at least one earlier entry).
        let isBest: Bool
    }

    enum Trend: Sendable, Equatable { case up, flat, down }

    struct Lift: Sendable, Equatable, Identifiable {
        let exerciseID: String
        let role: String?
        let name: String
        let latest: Double
        let best: Double
        let lastDay: Date
        let entries: Int
        /// `nil` with fewer than four entries.
        let trend: Trend?

        var id: String { exerciseID + "|" + (role ?? "") }
        var shareOfBest: Double { best > 0 ? latest / best : 0 }
    }

    /// - Parameter history: entries of the same exercise and role before today.
    static func compare(today e1rm: Double, history: [TrainingLogRow]) -> Comparison {
        let earlier = history.sorted { ($0.day, $0.recordedAt) < ($1.day, $1.recordedAt) }.compactMap(\.e1rm)
        guard !earlier.isEmpty else { return Comparison(vsRecent: nil, isBest: false) }
        let recent = earlier.suffix(recentCount)
        let mean = recent.reduce(0, +) / Double(recent.count)
        return Comparison(vsRecent: mean > 0 ? e1rm / mean - 1 : nil, isBest: e1rm > (earlier.max() ?? .infinity))
    }

    /// Main lifts with at least two entries, top sets first, then the most trained, at most `liftLimit`.
    static func lifts(rows: [TrainingLogRow], today: Date, calendar: Calendar = .current) -> [Lift] {
        let since = calendar.date(byAdding: .day, value: -activeDays, to: LocalDay.start(of: today, calendar: calendar)) ?? today
        let groups = Dictionary(grouping: rows.filter { $0.e1rm != nil && $0.status != .skipped }) { "\($0.exerciseID)|\($0.role ?? "")" }

        let lifts: [Lift] = groups.values.compactMap { group in
            let sorted = group.sorted { ($0.day, $0.recordedAt) < ($1.day, $1.recordedAt) }
            guard sorted.count >= 2, let last = sorted.last, last.day >= since, let latest = last.e1rm else { return nil }
            let values = sorted.compactMap(\.e1rm)
            var trend: Trend?
            if values.count >= 4 {
                let newer = (values[values.count - 1] + values[values.count - 2]) / 2
                let older = (values[values.count - 3] + values[values.count - 4]) / 2
                let change = older > 0 ? newer / older - 1 : 0
                trend = change >= trendThreshold ? .up : (change <= -trendThreshold ? .down : .flat)
            }
            let name = [last.exerciseName, PlanFormat.roleTitle(last.role)].compactMap { $0 }.joined(separator: " · ")
            return Lift(exerciseID: last.exerciseID, role: last.role, name: name, latest: latest,
                        best: values.max() ?? latest, lastDay: last.day, entries: values.count, trend: trend)
        }
        return Array(lifts.sorted { lhs, rhs in
            let lhsTop = lhs.role == "top", rhsTop = rhs.role == "top"
            if lhsTop != rhsTop { return lhsTop }
            if lhs.entries != rhs.entries { return lhs.entries > rhs.entries }
            return lhs.name < rhs.name
        }.prefix(liftLimit))
    }

    /// "+3 %", "−6 %", "±0 %".
    static func percent(_ change: Double) -> String {
        let value = Int((change * 100).rounded())
        if value == 0 { return "±0 %" }
        return value > 0 ? "+\(value) %" : "−\(abs(value)) %"
    }
}
