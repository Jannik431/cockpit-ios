import Charts
import SwiftData
import SwiftUI

/// Training load (session RPE × minutes): last 7 days, history by day/week/month, knee pain alongside.
struct LoadView: View {
    @Query(sort: \HealthWorkout.start) private var workouts: [HealthWorkout]
    @Query(sort: \CompletedSession.start) private var sessions: [CompletedSession]
    @Query(sort: \QuestionnaireEntry.day) private var entries: [QuestionnaireEntry]

    var body: some View {
        let loadEntries = TrainingData.loadEntries(workouts: workouts, logs: sessions)
        let today = LocalDay.logicalToday()
        ScrollView {
            LoadDashboard(
                entries: loadEntries,
                knee: TrainingData.kneePain(entries: entries, sessions: sessions),
                today: today,
                firstDay: loadEntries.map(\.day).min() ?? today
            )
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Theme.screenBackground)
        .navigationTitle("Belastung")
    }
}

/// The load screen without SwiftData, so it can be rendered with synthetic data.
struct LoadDashboard: View {
    let entries: [LoadEntry]
    let knee: [Date: KneeDay]
    let today: Date
    let firstDay: Date
    @State var period: LoadPeriod = .week

    var body: some View {
        let summary = LoadMetrics.summary(entries, today: today, firstDay: firstDay)
        let lastSevenDays = LoadMetrics.buckets(entries, period: .day, endingAt: today, count: LoadMetrics.acuteDays)
        let weeks = LoadMetrics.buckets(entries, period: .week, endingAt: today, count: LoadPeriod.week.defaultCount)

        VStack(spacing: Theme.spacing) {
            LoadStatusCard(summary: summary, days: lastSevenDays)
            LoadHistoryCard(entries: entries, today: today, period: $period)
            KneeLoadCard(
                days: LoadMetrics.buckets(entries, period: .day, endingAt: today, count: 14),
                knee: knee,
                today: today
            )
            if weeks.contains(where: { !$0.throwVolumes.isEmpty }) {
                ThrowVolumeCard(weeks: weeks)
            }
            LoadFiguresCard(summary: summary)
        }
    }
}

// MARK: - Last 7 days

private struct LoadStatusCard: View {
    let summary: LoadSummary
    /// The last 7 days, oldest first.
    let days: [LoadBucket]

    private var byKind: [(kind: SessionKind, load: Int)] {
        SessionKind.allCases.compactMap { kind in
            let load = days.compactMap { $0.byKind[kind] }.reduce(0, +)
            return load > 0 ? (kind, load) : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Letzte 7 Tage", systemImage: "flame.fill", tint: .accentColor, trailing: rangeText)

            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(MetricsFormat.load(summary.acute))
                        .font(Theme.number(.largeTitle))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("AU")
                        .font(Theme.number(.title3, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let zone = summary.zone {
                    StatusChip(text: zone.title, tint: zone.tint)
                } else {
                    StatusChip(text: "Vergleich ab 28 Tagen", tint: .gray)
                }
            }

            if !byKind.isEmpty {
                KindShareBar(parts: byKind)
            }

            HStack(alignment: .top) {
                StatValue(title: "Einheiten", value: "\(days.map(\.sessions).reduce(0, +))")
                StatValue(title: "Dauer", value: ExplorerFormat.duration(minutes: Double(days.map(\.minutes).reduce(0, +))))
                StatValue(title: "Ø Woche (4 Wo.)",
                          value: summary.chronicWeekly.map { MetricsFormat.load(Int($0.rounded())) } ?? MetricsFormat.missing,
                          unit: summary.chronicWeekly == nil ? "" : "AU")
            }

            if let ratio = summary.ratio {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Verhältnis zu den letzten 4 Wochen")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(ExplorerFormat.number(ratio, digits: 2))
                            .font(Theme.number(.subheadline))
                            .monospacedDigit()
                    }
                    RatioGauge(ratio: ratio)
                    if let zone = summary.zone {
                        Text(zone.explanation)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 2)
            }

            if summary.unrated > 0 {
                Label("\(summary.unrated) \(summary.unrated == 1 ? "Einheit" : "Einheiten") ohne RPE, die Last ist dadurch zu niedrig.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .card()
    }

    private var rangeText: String? {
        guard let first = days.first?.start, let last = days.last?.start else { return nil }
        let format = Date.FormatStyle.dateTime.day().month(.twoDigits).locale(ExplorerFormat.locale)
        return "\(first.formatted(format)) – \(last.formatted(format))"
    }
}

/// Horizontal bar split by session kind, with the load per kind below.
private struct KindShareBar: View {
    let parts: [(kind: SessionKind, load: Int)]

    var body: some View {
        let total = max(parts.map(\.load).reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 3) {
                    ForEach(parts, id: \.kind) { part in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(part.kind.tint.gradient)
                            .frame(width: max(6, (proxy.size.width - CGFloat(parts.count - 1) * 3) * CGFloat(part.load) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 10)

            HStack(spacing: 14) {
                ForEach(parts, id: \.kind) { part in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(part.kind.tint)
                            .frame(width: 8, height: 8)
                        Text(part.kind.title)
                            .foregroundStyle(.secondary)
                        Text(MetricsFormat.load(part.load))
                            .monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Acute : chronic ratio on a scale from 0 to 2 with the coloured zones.
private struct RatioGauge: View {
    let ratio: Double

    private static let maximum = 2.0
    private static let zones: [(range: ClosedRange<Double>, zone: LoadZone)] = [
        (0...LoadZone.lowerBound, .low),
        (LoadZone.lowerBound...LoadZone.upperBound, .optimal),
        (LoadZone.upperBound...LoadZone.highBound, .elevated),
        (LoadZone.highBound...maximum, .high),
    ]

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = width * min(max(ratio, 0), Self.maximum) / Self.maximum
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        ForEach(Self.zones, id: \.range.lowerBound) { item in
                            Capsule()
                                .fill(item.zone.tint.opacity(LoadZone(ratio: ratio) == item.zone ? 0.9 : 0.3))
                                .frame(width: max(0, width * (item.range.upperBound - item.range.lowerBound) / Self.maximum - 2))
                        }
                    }
                    .frame(height: 8)

                    Circle()
                        .fill(.white)
                        .frame(width: 18, height: 18)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .overlay(Circle().fill(LoadZone(ratio: ratio).tint).frame(width: 8, height: 8))
                        .offset(x: x - 9)
                }
                .frame(height: 18)
            }
            .frame(height: 18)

            GeometryReader { proxy in
                ForEach([LoadZone.lowerBound, LoadZone.upperBound, LoadZone.highBound], id: \.self) { mark in
                    Text(ExplorerFormat.number(mark, digits: 1))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize()
                        .position(x: proxy.size.width * mark / Self.maximum, y: 6)
                }
            }
            .frame(height: 12)
        }
        .accessibilityElement()
        .accessibilityLabel("Verhältnis \(ExplorerFormat.number(ratio, digits: 2)), \(LoadZone(ratio: ratio).title)")
    }
}

// MARK: - History

private struct LoadHistoryCard: View {
    let entries: [LoadEntry]
    let today: Date
    @Binding var period: LoadPeriod
    @State private var selectedID: String?

    private static let options: [SegmentedTabs<LoadPeriod>.Option] = [
        .init(value: .day, title: "Tage"),
        .init(value: .week, title: "Wochen"),
        .init(value: .month, title: "Monate"),
    ]

    var body: some View {
        let buckets = LoadMetrics.buckets(entries, period: period, endingAt: today, count: period.defaultCount)
        let completed = buckets.dropLast()
        let average = completed.isEmpty ? nil : Double(completed.map(\.total).reduce(0, +)) / Double(completed.count)
        let selected = buckets.first { id(of: $0) == selectedID }
        let kinds = SessionKind.allCases.filter { kind in buckets.contains { ($0.byKind[kind] ?? 0) > 0 } }

        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Verlauf", systemImage: "chart.bar.fill", tint: .accentColor)

            SegmentedTabs(options: Self.options, selection: $period)

            headline(selected: selected, current: buckets.last, average: average)
                .animation(.snappy, value: selectedID)

            Chart {
                ForEach(buckets) { bucket in
                    let isCurrent = bucket.id == buckets.last?.id
                    let dimmed = selected.map { $0.id != bucket.id } ?? false
                    ForEach(SessionKind.allCases, id: \.self) { kind in
                        if let load = bucket.byKind[kind], load > 0 {
                            BarMark(x: .value("Zeitraum", id(of: bucket)), y: .value("Last", load), width: .ratio(0.62))
                                .foregroundStyle(by: .value("Art", kind.title))
                                .cornerRadius(4)
                                .opacity(dimmed ? 0.3 : (isCurrent ? 0.55 : 1))
                        }
                    }
                }
                if let average, average > 0 {
                    RuleMark(y: .value("Durchschnitt", average))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text("Ø \(MetricsFormat.load(Int(average.rounded())))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .chartForegroundStyleScale(domain: SessionKind.allCases.map(\.title), range: SessionKind.allCases.map(\.tint))
            .chartLegend(.hidden)
            .chartXSelection(value: $selectedID)
            .chartXAxis {
                AxisMarks(values: buckets.map { id(of: $0) }) { value in
                    if let id = value.as(String.self), let bucket = buckets.first(where: { self.id(of: $0) == id }) {
                        AxisValueLabel(centered: true) {
                            Text(axisLabel(bucket))
                                .font(.caption2)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(.secondary.opacity(0.4))
                    AxisValueLabel {
                        if let load = value.as(Int.self) { Text(MetricsFormat.load(load)) }
                    }
                }
            }
            .frame(height: 200)

            HStack {
                DotLegend(items: kinds.map { ($0.title, $0.tint) })
                Spacer()
                Text("Blasse Säule: läuft noch")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .card()
        .onChange(of: period) { selectedID = nil }
    }

    @ViewBuilder
    private func headline(selected: LoadBucket?, current: LoadBucket?, average: Double?) -> some View {
        if let bucket = selected ?? current {
            VStack(alignment: .leading, spacing: 2) {
                Text(selected == nil ? currentTitle : title(of: bucket))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(MetricsFormat.load(bucket.total))
                        .font(Theme.number(.title))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("AU")
                        .font(Theme.number(.subheadline, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(details(of: bucket, average: selected == nil ? average : nil))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private var currentTitle: String {
        switch period {
        case .day: "Heute"
        case .week: "Diese Woche"
        case .month: "Dieser Monat"
        }
    }

    private func details(of bucket: LoadBucket, average: Double?) -> String {
        var parts = ["\(bucket.sessions) \(bucket.sessions == 1 ? "Einheit" : "Einheiten")"]
        if bucket.minutes > 0 { parts.append(ExplorerFormat.duration(minutes: Double(bucket.minutes))) }
        if bucket.unrated > 0 { parts.append("\(bucket.unrated) ohne RPE") }
        var text = parts.joined(separator: " · ")
        if let average, average > 0 {
            text += "\nØ \(MetricsFormat.load(Int(average.rounded()))) AU pro \(period == .day ? "Tag" : period == .week ? "Woche" : "Monat")"
        }
        return text
    }

    private func id(of bucket: LoadBucket) -> String {
        String(Int(bucket.start.timeIntervalSince1970))
    }

    private func axisLabel(_ bucket: LoadBucket) -> String {
        switch period {
        case .day:
            return WeekdayLabel.short(bucket.start)
        case .week:
            return "\(Calendar(identifier: .iso8601).component(.weekOfYear, from: bucket.start))"
        case .month:
            return bucket.start.formatted(.dateTime.month(.abbreviated).locale(ExplorerFormat.locale))
        }
    }

    private func title(of bucket: LoadBucket) -> String {
        let locale = ExplorerFormat.locale
        switch period {
        case .day:
            return bucket.start.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
        case .week:
            let week = Calendar(identifier: .iso8601).component(.weekOfYear, from: bucket.start)
            let last = bucket.end.addingTimeInterval(-3600)
            let format = Date.FormatStyle.dateTime.day().month(.twoDigits).locale(locale)
            return "KW \(week) · \(bucket.start.formatted(format)) – \(last.formatted(format))"
        case .month:
            return bucket.start.formatted(.dateTime.month(.wide).year().locale(locale))
        }
    }
}

// MARK: - Knee

/// Two-letter weekday ("Mo", "Di"); German one-letter labels are ambiguous (D = Di/Do).
enum WeekdayLabel {
    private static let names = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]

    static func short(_ date: Date, calendar: Calendar = .current) -> String {
        names[calendar.component(.weekday, from: date) - 1]
    }
}

enum KneeScale {
    /// 0–2 little, 3–4 noticeable, from 5 strong.
    static func tint(for value: Int) -> Color {
        switch value {
        case ...2: .green
        case 3...4: .yellow
        default: .orange
        }
    }
}

/// Last 14 days: daily load as bars, the day's highest knee pain as a coloured value below.
private struct KneeLoadCard: View {
    let days: [LoadBucket]
    let knee: [Date: KneeDay]
    let today: Date

    var body: some View {
        let maxLoad = max(days.map(\.total).max() ?? 0, 1)
        let values = days.compactMap { knee[$0.start]?.highest }

        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Knie & Belastung", systemImage: "figure.walk", tint: .purple, trailing: "14 Tage")

            if !values.isEmpty {
                HStack(alignment: .top) {
                    StatValue(title: "Ø Knie", value: ExplorerFormat.number(Double(values.reduce(0, +)) / Double(values.count)))
                    StatValue(title: "Höchster Wert", value: "\(values.max() ?? 0)")
                    StatValue(title: "Tage ab 3", value: "\(values.filter { $0 >= 3 }.count)")
                }
            }

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(days) { day in
                    let isToday = day.start == today
                    VStack(spacing: 6) {
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(day.total > 0 ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.08))
                                .frame(height: max(3, 54 * CGFloat(day.total) / CGFloat(maxLoad)))
                        }
                        .frame(height: 54)

                        kneeBadge(knee[day.start]?.highest)

                        Text(WeekdayLabel.short(day.start))
                            .font(.caption2.weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            Text("Säule: Tageslast · Zahl: höchster Knieschmerz des Tages (0–10), morgens oder im Training. – = nicht erfasst.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    @ViewBuilder
    private func kneeBadge(_ value: Int?) -> some View {
        if let value {
            Text("\(value)")
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(KneeScale.tint(for: value) == .yellow ? Color.primary : KneeScale.tint(for: value))
                .frame(width: 20, height: 20)
                .background(KneeScale.tint(for: value).opacity(0.22), in: .circle)
        } else {
            Text(MetricsFormat.missing)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 20, height: 20)
        }
    }
}

// MARK: - Throwing volume

private struct ThrowVolumeCard: View {
    let weeks: [LoadBucket]

    private static let colors: [Color] = [.cyan.opacity(0.35), .cyan.opacity(0.7), .yellow, .orange]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Wurfvolumen", systemImage: "figure.handball", tint: .cyan, trailing: "Einheiten pro Woche")

            Chart {
                ForEach(weeks) { week in
                    ForEach(week.throwVolumes.keys.sorted(), id: \.self) { index in
                        BarMark(x: .value("Woche", label(week)), y: .value("Einheiten", week.throwVolumes[index] ?? 0), width: .ratio(0.62))
                            .foregroundStyle(by: .value("Wurfvolumen", SessionScales.throwVolumes[index]))
                            .cornerRadius(3)
                    }
                }
            }
            .chartForegroundStyleScale(domain: SessionScales.throwVolumes, range: Self.colors)
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel(centered: true).font(.caption2) }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(.secondary.opacity(0.4))
                    AxisValueLabel()
                }
            }
            .frame(height: 140)

            DotLegend(items: Array(zip(SessionScales.throwVolumes, Self.colors)).map { ($0.0, $0.1) })
        }
        .card()
    }

    private func label(_ week: LoadBucket) -> String {
        "\(Calendar(identifier: .iso8601).component(.weekOfYear, from: week.start))"
    }
}

// MARK: - Figures

private struct LoadFiguresCard: View {
    let summary: LoadSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Weitere Kennzahlen", systemImage: "function", tint: .secondary, trailing: "letzte 7 Tage")

            figure(
                title: "Monotonie",
                value: summary.monotony.map { ExplorerFormat.number($0, digits: 2) } ?? MetricsFormat.missing,
                text: "Wie gleichförmig die Tage waren. Über 2 heißt: kaum Wechsel zwischen harten und leichten Tagen."
            )
            Divider()
            figure(
                title: "Strain",
                value: summary.strain.map { MetricsFormat.load(Int($0.rounded())) } ?? MetricsFormat.missing,
                text: "Wochenlast × Monotonie. Steigt, wenn viel und zugleich gleichförmig trainiert wird."
            )

            Text("Last = Session-RPE × Minuten in AU (Foster). Das Verhältnis zu den letzten 4 Wochen ist in der Sportwissenschaft umstritten und nur ein grober Hinweis.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private func figure(title: String, value: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(Theme.number(.title3))
                .monospacedDigit()
        }
    }
}
