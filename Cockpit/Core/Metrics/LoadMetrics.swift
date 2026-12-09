import Foundation

/// One training session for load monitoring. `load` is session RPE × minutes (Foster), `nil` without RPE.
nonisolated struct LoadEntry: Sendable, Equatable {
    let day: Date
    let kind: SessionKind
    let load: Int?
    var throwVolume: Int?
    /// Session duration; `nil` if unknown.
    var minutes: Int?
}

/// Granularity of the load chart.
nonisolated enum LoadPeriod: String, CaseIterable, Sendable {
    case day
    case week
    case month

    /// How many periods the chart shows.
    var defaultCount: Int {
        switch self {
        case .day: 14
        case .week: 12
        case .month: 6
        }
    }

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
    }
}

/// Load of one day, week (Monday to Sunday) or month.
nonisolated struct LoadBucket: Sendable, Equatable, Identifiable {
    let start: Date
    /// Exclusive end.
    let end: Date
    var byKind: [SessionKind: Int] = [:]
    var sessions = 0
    /// Sum of known session durations.
    var minutes = 0
    /// Sessions without RPE: their load is unknown, so the total is a lower bound.
    var unrated = 0
    /// Handball sessions per throwing-volume index.
    var throwVolumes: [Int: Int] = [:]

    var id: Date { start }
    var total: Int { byKind.values.reduce(0, +) }

    func contains(_ day: Date) -> Bool { day >= start && day < end }
}

/// Acute : chronic ratio in ranges commonly used in practice (Gabbett 2016). Orientation only.
nonisolated enum LoadZone: Sendable, Equatable {
    case low
    case optimal
    case elevated
    case high

    static let lowerBound = 0.8
    static let upperBound = 1.3
    static let highBound = 1.5

    init(ratio: Double) {
        switch ratio {
        case ..<Self.lowerBound: self = .low
        case ...Self.upperBound: self = .optimal
        case ...Self.highBound: self = .elevated
        default: self = .high
        }
    }
}

nonisolated struct LoadSummary: Sendable, Equatable {
    /// Sum of the last 7 days including today.
    let acute: Int
    /// Mean weekly load over the last 28 days; `nil` with less than 28 days of history.
    let chronicWeekly: Double?
    /// Acute : chronic workload ratio. Shown with a caveat, it is debated in sports science.
    let ratio: Double?
    /// Foster: mean / standard deviation of the last 7 daily loads; `nil` if they do not vary.
    let monotony: Double?
    /// Foster: weekly load × monotony.
    let strain: Double?
    /// Sessions in the last 7 days without RPE.
    let unrated: Int

    var zone: LoadZone? { ratio.map(LoadZone.init(ratio:)) }
}

nonisolated enum LoadMetrics {
    static let acuteDays = 7
    static let chronicDays = 28

    /// Load per day; days without sessions have load 0 (no training is a real zero).
    static func dailyLoads(_ entries: [LoadEntry], days: [Date]) -> [Date: Int] {
        let byDay = Dictionary(grouping: entries, by: \.day).mapValues { $0.compactMap(\.load).reduce(0, +) }
        return Dictionary(uniqueKeysWithValues: days.map { ($0, byDay[$0] ?? 0) })
    }

    /// The last `count` days, weeks (Monday start) or months up to the one containing `today`, oldest first.
    static func buckets(
        _ entries: [LoadEntry],
        period: LoadPeriod,
        endingAt today: Date,
        count: Int,
        calendar: Calendar = .current
    ) -> [LoadBucket] {
        var cal = calendar
        cal.firstWeekday = 2
        guard count > 0, let current = cal.dateInterval(of: period.component, for: today)?.start else { return [] }
        var buckets: [LoadBucket] = (0..<count).reversed().compactMap { offset in
            guard let start = cal.date(byAdding: period.component, value: -offset, to: current),
                  let end = cal.date(byAdding: period.component, value: 1, to: start) else { return nil }
            return LoadBucket(start: start, end: end)
        }

        for entry in entries {
            guard let index = buckets.firstIndex(where: { $0.contains(entry.day) }) else { continue }
            buckets[index].sessions += 1
            buckets[index].minutes += entry.minutes ?? 0
            if let load = entry.load {
                buckets[index].byKind[entry.kind, default: 0] += load
            } else {
                buckets[index].unrated += 1
            }
            if entry.kind == .handball, let volume = entry.throwVolume {
                buckets[index].throwVolumes[volume, default: 0] += 1
            }
        }
        return buckets
    }

    /// - Parameter firstDay: first day the app has training data for (history length for the chronic load).
    static func summary(_ entries: [LoadEntry], today: Date, firstDay: Date, calendar: Calendar = .current) -> LoadSummary {
        let acuteDays = LocalDay.window(endingAt: today, count: Self.acuteDays, calendar: calendar)
        let chronicDays = LocalDay.window(endingAt: today, count: Self.chronicDays, calendar: calendar)
        let daily = dailyLoads(entries, days: chronicDays)

        let acuteLoads = acuteDays.map { Double(daily[$0] ?? 0) }
        let acute = Int(acuteLoads.reduce(0, +))

        let hasChronicHistory = chronicDays.first.map { firstDay <= $0 } ?? false
        let chronicWeekly = hasChronicHistory ? Double(chronicDays.map { daily[$0] ?? 0 }.reduce(0, +)) / 4 : nil
        let ratio = chronicWeekly.flatMap { $0 > 0 ? Double(acute) / $0 : nil }

        let mean = acuteLoads.reduce(0, +) / Double(acuteLoads.count)
        let variance = acuteLoads.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(acuteLoads.count)
        let sd = variance.squareRoot()
        let monotony = sd > 0 ? mean / sd : nil

        let acuteSet = Set(acuteDays)
        let unrated = entries.filter { $0.load == nil && acuteSet.contains($0.day) }.count

        return LoadSummary(
            acute: acute,
            chronicWeekly: chronicWeekly,
            ratio: ratio,
            monotony: monotony,
            strain: monotony.map { Double(acute) * $0 },
            unrated: unrated
        )
    }
}
