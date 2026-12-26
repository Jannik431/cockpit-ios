import Charts
import SwiftUI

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

        VStack(spacing: Theme.m) {
            if entries.isEmpty {
                EmptyStateCard(title: "Noch keine Belastung", text: "Erscheint nach der ersten Einheit mit RPE.")
            } else {
                cards(summary: summary, lastSevenDays: lastSevenDays, weeks: weeks)
            }
        }
    }

    @ViewBuilder
    private func cards(summary: LoadSummary, lastSevenDays: [LoadBucket], weeks: [LoadBucket]) -> some View {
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
        VStack(alignment: .leading, spacing: Theme.m) {
            CardHeader(title: "Letzte 7 Tage", trailing: rangeText,
                       info: "Last = RPE × Minuten (AU, nach Foster). Der Vergleich mit den letzten 4 Wochen ist ein grober Hinweis und in der Sportwissenschaft umstritten.")

            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.xs) {
                    Text(MetricsFormat.load(summary.acute))
                        .font(.metric)
                        .contentTransition(.numericText())
                    Text("AU")
                        .font(.cardTitle)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if let zone = summary.zone {
                    StatusText(text: zone.title, tone: zone.tone)
                } else {
                    StatusText(text: "Vergleich ab 28 Tagen", tone: .neutral)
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
                VStack(alignment: .leading, spacing: Theme.s) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Verhältnis zu den letzten 4 Wochen")
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(ExplorerFormat.number(ratio, digits: 2))
                            .font(.bodyText.weight(.semibold))
                    }
                    RatioGauge(ratio: ratio)
                    if let zone = summary.zone {
                        Text(zone.explanation)
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 2)
            }

            if summary.unrated > 0 {
                HintRow(text: "\(summary.unrated) \(summary.unrated == 1 ? "Einheit" : "Einheiten") ohne RPE, die Last ist zu niedrig.", tone: .caution)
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
        VStack(alignment: .leading, spacing: Theme.s) {
            GeometryReader { proxy in
                HStack(spacing: Theme.xs) {
                    ForEach(parts, id: \.kind) { part in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(part.kind.series)
                            .frame(width: max(6, (proxy.size.width - CGFloat(parts.count - 1) * Theme.xs) * CGFloat(part.load) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 10)

            HStack(spacing: Theme.m) {
                ForEach(parts, id: \.kind) { part in
                    HStack(spacing: Theme.xs) {
                        Circle()
                            .fill(part.kind.series)
                            .frame(width: 8, height: 8)
                        Text(part.kind.title)
                            .foregroundStyle(Theme.textSecondary)
                        Text(MetricsFormat.load(part.load))
                    }
                    .font(.detail)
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
        VStack(spacing: Theme.xs) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = width * min(max(ratio, 0), Self.maximum) / Self.maximum
                ZStack(alignment: .leading) {
                    HStack(spacing: Theme.xs) {
                        ForEach(Self.zones, id: \.range.lowerBound) { item in
                            Capsule()
                                .fill(LoadZone(ratio: ratio) == item.zone ? item.zone.tone.mark : Theme.track)
                                .frame(width: max(0, width * (item.range.upperBound - item.range.lowerBound) / Self.maximum - 3))
                        }
                    }
                    .frame(height: 8)

                    Circle()
                        .fill(Theme.cardBackground)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(LoadZone(ratio: ratio).tone.mark, lineWidth: 4))
                        .offset(x: x - 9)
                }
                .frame(height: 18)
            }
            .frame(height: 18)

            GeometryReader { proxy in
                ForEach([LoadZone.lowerBound, LoadZone.upperBound, LoadZone.highBound], id: \.self) { mark in
                    Text(ExplorerFormat.number(mark, digits: 1))
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                        .position(x: proxy.size.width * mark / Self.maximum, y: 9)
                }
            }
            .frame(height: 18)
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

        VStack(alignment: .leading, spacing: Theme.m) {
            CardHeader(title: "Verlauf", trailing: "Blass: läuft noch")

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
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .chartForegroundStyleScale(domain: SessionKind.allCases.map(\.title), range: SessionKind.allCases.map(\.series))
            .chartLegend(.hidden)
            .chartXSelection(value: $selectedID)
            .chartXAxis {
                AxisMarks(values: buckets.map { id(of: $0) }) { value in
                    if let id = value.as(String.self), let bucket = buckets.first(where: { self.id(of: $0) == id }) {
                        AxisValueLabel(centered: true) {
                            Text(axisLabel(bucket))
                                .font(.detail)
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

            DotLegend(items: kinds.map { ($0.title, $0.series) })
        }
        .card()
        .onChange(of: period) { selectedID = nil }
    }

    @ViewBuilder
    private func headline(selected: LoadBucket?, current: LoadBucket?, average: Double?) -> some View {
        if let bucket = selected ?? current {
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text(selected == nil ? currentTitle : title(of: bucket))
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: Theme.xs) {
                    Text(MetricsFormat.load(bucket.total))
                        .font(.metric)
                        .contentTransition(.numericText())
                    Text("AU")
                        .font(.bodyText.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(details(of: bucket, average: selected == nil ? average : nil))
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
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
        return text.unitsKeptTogether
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
    /// 0–2 little, 3–5 noticeable, above 5 the same limit as the red knee light.
    static func tone(for value: Int) -> StatusTone {
        switch value {
        case ...2: .good
        case 3...5: .caution
        default: .critical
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

        VStack(alignment: .leading, spacing: Theme.m) {
            CardHeader(title: "Knie und Belastung", trailing: "14 Tage",
                       info: "Säule: Tageslast. Zahl: höchster Knieschmerz des Tages von 0 bis 10, morgens oder im Training. – heißt nicht erfasst.")

            if !values.isEmpty {
                HStack(alignment: .top) {
                    StatValue(title: "Ø Knie", value: ExplorerFormat.number(Double(values.reduce(0, +)) / Double(values.count)))
                    StatValue(title: "Höchster Wert", value: "\(values.max() ?? 0)")
                    StatValue(title: "Tage ab 3", value: "\(values.filter { $0 >= 3 }.count)")
                }
            }

            HStack(alignment: .bottom, spacing: Theme.xs) {
                ForEach(days) { day in
                    let isToday = day.start == today
                    VStack(spacing: Theme.s) {
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(day.total > 0 ? Theme.primary : Theme.track)
                                .frame(height: max(3, 54 * CGFloat(day.total) / CGFloat(maxLoad)))
                        }
                        .frame(height: 54)

                        kneeBadge(knee[day.start]?.highest)

                        Text(WeekdayLabel.short(day.start))
                            .font(.detail.weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? Theme.text : Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .card()
    }

    @ViewBuilder
    private func kneeBadge(_ value: Int?) -> some View {
        if let value {
            Text("\(value)")
                .font(.detail.weight(.bold))
                .foregroundStyle(KneeScale.tone(for: value).text)
                .frame(height: 20)
        } else {
            Text(MetricsFormat.missing)
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
                .frame(height: 20)
        }
    }
}

// MARK: - Throwing volume

private struct ThrowVolumeCard: View {
    let weeks: [LoadBucket]

    private static let colors: [Color] = [0.25, 0.45, 0.7, 1].map { Theme.primary.opacity($0) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            CardHeader(title: "Wurfvolumen", trailing: "Einheiten pro Woche")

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
                AxisMarks { _ in AxisValueLabel(centered: true).font(.detail) }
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
        VStack(alignment: .leading, spacing: Theme.m) {
            CardHeader(title: "Weitere Kennzahlen", trailing: "Letzte 7 Tage")

            figure(
                title: "Monotonie",
                value: summary.monotony.map { ExplorerFormat.number($0, digits: 2) } ?? MetricsFormat.missing,
                text: "Über 2: kaum Wechsel zwischen harten und leichten Tagen."
            )
            Divider()
            figure(
                title: "Strain",
                value: summary.strain.map { MetricsFormat.load(Int($0.rounded())) } ?? MetricsFormat.missing,
                text: "Wochenlast × Monotonie."
            )
        }
        .card()
    }

    private func figure(title: String, value: String, text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text(title)
                    .font(.bodyText.weight(.medium))
                Text(text)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.cardTitle)
        }
    }
}
