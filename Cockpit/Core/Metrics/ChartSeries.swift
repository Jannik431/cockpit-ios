import Foundation

nonisolated struct ChartPoint: Sendable, Equatable, Identifiable {
    let day: Date
    let value: Double
    /// Points are only connected within a segment, so missing days show up as gaps instead of being interpolated.
    let segment: Int
    /// True if the point has no neighbour in its segment (would be invisible as a line).
    let isolated: Bool

    var id: Date { day }
}

nonisolated enum ChartSeries {
    /// Mean of the values in the `window` days up to and including each day.
    /// Days with fewer than `minimumValues` values in their window get no mean (a gap, not an estimate).
    static func rollingMean(days: [Date], values: [Date: Double], window: Int = 7, minimumValues: Int = 4,
                            calendar: Calendar = .current) -> [Date: Double] {
        var result: [Date: Double] = [:]
        for day in days {
            let windowValues = LocalDay.window(endingAt: day, count: window, calendar: calendar).compactMap { values[$0] }
            guard windowValues.count >= minimumValues else { continue }
            result[day] = windowValues.reduce(0, +) / Double(windowValues.count)
        }
        return result
    }

    /// - Parameter maxGap: missing days that are still bridged by the line. 0 for daily values (every missing day
    ///   is a gap); larger for values that are not measured daily, such as weigh-ins.
    static func points(days: [Date], values: [Date: Double], maxGap: Int = 0) -> [ChartPoint] {
        var raw: [(day: Date, value: Double, segment: Int)] = []
        var segment = 0
        var missing = 0
        for day in days {
            guard let value = values[day] else {
                missing += 1
                continue
            }
            if missing > maxGap, !raw.isEmpty { segment += 1 }
            missing = 0
            raw.append((day, value, segment))
        }
        let sizes = Dictionary(grouping: raw, by: \.segment).mapValues(\.count)
        return raw.map { ChartPoint(day: $0.day, value: $0.value, segment: $0.segment, isolated: sizes[$0.segment] == 1) }
    }
}
