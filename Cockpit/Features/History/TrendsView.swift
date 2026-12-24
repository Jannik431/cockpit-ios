import Charts
import SwiftData
import SwiftUI

/// Metrics that can be followed over weeks and months.
enum TrendMetric: String, CaseIterable, Identifiable {
    case zeppHRV
    case appleHRV
    case restingHR
    case sleep
    case weight

    static let storageKey = "trends.metric"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zeppHRV: "HRV Zepp"
        case .appleHRV: "HRV Apple"
        case .restingHR: "Ruhepuls"
        case .sleep: "Schlaf"
        case .weight: "Gewicht"
        }
    }

    /// Metric with a personal norm; weight has none.
    var baseline: BaselineMetric? {
        switch self {
        case .zeppHRV: .zeppRMSSD
        case .appleHRV: .hrv
        case .restingHR: .restingHR
        case .sleep: .sleep
        case .weight: nil
        }
    }

    var systemImage: String { baseline?.systemImage ?? "scalemass.fill" }
    var accent: Color { baseline?.accent ?? .blue }

    var source: String {
        switch self {
        case .zeppHRV: "RMSSD aus der Zepp-App, eingetragen im Morgen-Check. Nicht mit dem Apple-Wert (SDNN) vergleichbar, darum mit eigener Norm."
        case .appleHRV: "SDNN aus Apple Health, Mittel der Messungen in der Nacht."
        case .restingHR: "Ruhepuls aus Apple Health."
        case .sleep: "Schlafdauer der Nacht vor dem Tag, aus Apple Health."
        case .weight: "Morgens nüchtern gewogen. Einzelne Wiegungen schwanken durch Wasser und Essen um 1–2 kg, aussagekräftig ist die Linie."
        }
    }

    /// The smoothed line: mean of the last 7 days, for weight the mean of the last 3 weigh-ins.
    var lineTitle: String { self == .weight ? "Ø 3 Wiegungen" : "Ø 7 Tage" }

    func format(_ value: Double?) -> String {
        guard let baseline else { return value.map { "\(ExplorerFormat.number($0)) kg" } ?? MetricsFormat.missing }
        return MetricsFormat.value(value, for: baseline)
    }

    func parts(_ value: Double?) -> [MetricsFormat.ValuePart] {
        guard let baseline else {
            return [MetricsFormat.ValuePart(number: value.map { ExplorerFormat.number($0) } ?? MetricsFormat.missing,
                                            unit: value == nil ? "" : "kg")]
        }
        return MetricsFormat.valueParts(value, for: baseline)
    }

    /// Values keyed by local day.
    func values(days: [DailyMetrics], entries: [QuestionnaireEntry]) -> [Date: Double] {
        switch self {
        case .zeppHRV:
            QuestionnaireEntry.values(of: "hrv_rmssd_zepp", from: entries.filter { $0.phase == CheckInPhase.morning.rawValue })
        case .weight:
            Dictionary(TrainingData.weightPoints(from: entries).map { ($0.day, $0.kg) }, uniquingKeysWith: { first, _ in first })
        case .appleHRV, .restingHR, .sleep:
            DailyMetrics.values(for: baseline!, from: days)
        }
    }
}

struct TrendsView: View {
    @Query(sort: \DailyMetrics.day) private var days: [DailyMetrics]
    @Query(sort: \QuestionnaireEntry.day) private var entries: [QuestionnaireEntry]
    @Query private var exerciseLogs: [ExerciseLog]
    @AppStorage(TrendMetric.storageKey) private var metric: TrendMetric = .zeppHRV

    var body: some View {
        ScrollView {
            TrendsDashboard(days: days, entries: entries, today: LocalDay.logicalToday(), metric: $metric,
                            lifts: PerformanceForm.lifts(rows: exerciseLogs.map(\.row), today: LocalDay.logicalToday()))
                .padding(.horizontal)
                .padding(.bottom, 24)
        }
        .background(Theme.screenBackground)
        .navigationTitle("Trends")
    }
}

/// The trends screen without SwiftData, so it can be rendered with synthetic data.
struct TrendsDashboard: View {
    let days: [DailyMetrics]
    let entries: [QuestionnaireEntry]
    let today: Date
    @Binding var metric: TrendMetric
    /// Main lifts for the strength card; `nil` hides it (screenshots of the body metrics only).
    var lifts: [PerformanceForm.Lift]?
    @State var rangeDays = 90

    var body: some View {
        let values = metric.values(days: days, entries: entries)
        VStack(spacing: Theme.spacing) {
            MetricPicker(selection: $metric)
            TrendCard(metric: metric, values: values, today: today, rangeDays: $rangeDays)
                .id(metric)
            InfoRow(metric: metric)
            if let lifts {
                PerformanceCard(lifts: lifts)
            }
        }
    }
}

/// One button per metric, side by side (no scrolling, so all five are always visible).
private struct MetricPicker: View {
    @Binding var selection: TrendMetric

    var body: some View {
        HStack(spacing: 6) {
            ForEach(TrendMetric.allCases) { metric in
                let isSelected = metric == selection
                Button {
                    withAnimation(.snappy) { selection = metric }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: metric.systemImage)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isSelected ? Color.white : metric.accent)
                        Text(metric.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(isSelected ? AnyShapeStyle(metric.accent.gradient) : AnyShapeStyle(Theme.cardBackground),
                                in: .rect(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.cardBorder, lineWidth: isSelected ? 0 : 1))
                    .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

private struct TrendCard: View {
    let metric: TrendMetric
    let values: [Date: Double]
    let today: Date
    @Binding var rangeDays: Int
    @State private var selectedDate: Date?

    private static let ranges: [SegmentedTabs<Int>.Option] = [
        .init(value: 30, title: "30 Tage"),
        .init(value: 90, title: "90 Tage"),
        .init(value: 365, title: "1 Jahr"),
    ]

    private var chartDays: [Date] { LocalDay.window(endingAt: today, count: rangeDays) }

    var body: some View {
        let days = chartDays
        let inRange = days.compactMap { day in values[day].map { (day: day, value: $0) } }
        let line = smoothed(days: days)
        let latest = inRange.last
        let assessment = metric.baseline.map { BaselineCalculator.assess($0, on: latest?.day ?? today, values: values) }
        let normRange = assessment?.norm.map { BaselineCalculator.normRange($0, logScale: metric.baseline?.usesLogScale ?? false) }
        let selected = selectedDate.flatMap { date in inRange.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) } }

        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: metric.title, systemImage: metric.systemImage, tint: metric.accent)

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    BigValue(parts: metric.parts((selected ?? latest)?.value))
                        .contentTransition(.numericText())
                    Text(caption(for: selected ?? latest, isSelection: selected != nil, line: line))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if selected == nil, let assessment {
                    chip(assessment)
                }
            }
            .animation(.snappy, value: selected?.day)

            SegmentedTabs(options: Self.ranges, selection: $rangeDays, compact: true)

            if inRange.isEmpty {
                ContentUnavailableView("Keine Werte", systemImage: metric.systemImage,
                                       description: Text(metric == .zeppHRV || metric == .weight
                                                         ? "Wird im Morgen-Check eingetragen."
                                                         : "Für diesen Zeitraum liegen keine Werte aus Apple Health vor."))
                    .frame(height: 220)
            } else {
                chart(inRange: inRange, line: line, normRange: normRange, median: assessment?.norm?.median, selected: selected)
                    .frame(height: 220)

                legend(hasNorm: normRange != nil)

                Divider()

                HStack(alignment: .top) {
                    let numbers = inRange.map(\.value)
                    StatValue(title: "Ø", value: metric.format(numbers.reduce(0, +) / Double(numbers.count)))
                    StatValue(title: "Min", value: metric.format(numbers.min()))
                    StatValue(title: "Max", value: metric.format(numbers.max()))
                    StatValue(title: "Werte", value: "\(inRange.count)/\(days.count)")
                }
                if metric == .weight, let change = WeightTrend.weeklyChange(inRange.map { WeightPoint(day: $0.day, kg: $0.value) }) {
                    Text("Trend \(change < 0 ? "−" : "+")\(ExplorerFormat.number(abs(change), digits: 2)) kg pro Woche")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .card()
        .onChange(of: rangeDays) { selectedDate = nil }
    }

    // MARK: Chart

    private func chart(inRange: [(day: Date, value: Double)], line: [Date: Double], normRange: ClosedRange<Double>?,
                       median: Double?, selected: (day: Date, value: Double)?) -> some View {
        let color = metric.accent
        // Weigh-ins are a few days apart: bridge up to a week, so the trend line stays one line.
        let linePoints = ChartSeries.points(days: chartDays, values: line, maxGap: metric == .weight ? 7 : 0)
        let showDaily = rangeDays <= 90

        return Chart {
            if let normRange {
                RectangleMark(
                    xStart: .value("Beginn", domain.lowerBound),
                    xEnd: .value("Ende", domain.upperBound),
                    yStart: .value("Norm unten", normRange.lowerBound),
                    yEnd: .value("Norm oben", normRange.upperBound)
                )
                .foregroundStyle(color.opacity(0.1))
            }
            if let median {
                RuleMark(y: .value("Norm", median))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(color.opacity(0.4))
            }

            ForEach(inRange, id: \.day) { point in
                PointMark(x: .value("Tag", point.day, unit: .day), y: .value("Wert", point.value))
                    .foregroundStyle(color.opacity(showDaily ? 0.35 : 0.22))
                    .symbolSize(showDaily ? 22 : 10)
            }

            ForEach(linePoints) { point in
                LineMark(x: .value("Tag", point.day, unit: .day), y: .value("Linie", point.value),
                         series: .value("Abschnitt", point.segment))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }

            if let selected {
                RuleMark(x: .value("Auswahl", selected.day, unit: .day))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Tag", selected.day, unit: .day), y: .value("Wert", selected.value))
                    .foregroundStyle(Theme.cardBackground)
                    .symbolSize(150)
                PointMark(x: .value("Tag", selected.day, unit: .day), y: .value("Wert", selected.value))
                    .foregroundStyle(color)
                    .symbolSize(70)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: yDomain(values: inRange.map(\.value) + line.values, normRange: normRange))
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.secondary.opacity(0.3))
                AxisValueLabel(format: rangeDays > 90
                               ? .dateTime.month(.abbreviated).locale(ExplorerFormat.locale)
                               : .dateTime.day().month(.abbreviated).locale(ExplorerFormat.locale))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.secondary.opacity(0.3))
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(axisText(number)) }
                }
            }
        }
    }

    private func legend(hasNorm: Bool) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Circle().fill(metric.accent.opacity(0.4)).frame(width: 7, height: 7)
                Text(metric == .weight ? "Wiegung" : "Tageswert")
            }
            HStack(spacing: 5) {
                Capsule().fill(metric.accent).frame(width: 14, height: 3)
                Text(metric.lineTitle)
            }
            if hasNorm {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(metric.accent.opacity(0.18)).frame(width: 12, height: 9)
                    Text("Normbereich")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    // MARK: Helpers

    /// 7-day mean (at least 4 values), for weight the trend of the last 3 weigh-ins.
    private func smoothed(days: [Date]) -> [Date: Double] {
        if metric == .weight {
            let points = values.map { WeightPoint(day: $0.key, kg: $0.value) }
            let range = Set(days)
            return Dictionary(WeightTrend.trend(points).filter { range.contains($0.day) }.map { ($0.day, $0.kg) },
                              uniquingKeysWith: { first, _ in first })
        }
        return ChartSeries.rollingMean(days: days, values: values)
    }

    private var domain: ClosedRange<Date> {
        let days = chartDays
        return (days.first ?? today).addingTimeInterval(-43_200)...(days.last ?? today).addingTimeInterval(43_200)
    }

    private func yDomain(values: [Double], normRange: ClosedRange<Double>?) -> ClosedRange<Double> {
        var all = values
        if let normRange { all += [normRange.lowerBound, normRange.upperBound] }
        guard let low = all.min(), let high = all.max() else { return 0...1 }
        let padding = max((high - low) * 0.12, metric == .weight ? 0.3 : 1)
        return (low - padding)...(high + padding)
    }

    private func axisText(_ value: Double) -> String {
        switch metric {
        case .sleep: "\(ExplorerFormat.number(value / 60, digits: 1)) h"
        case .weight: ExplorerFormat.number(value)
        default: ExplorerFormat.number(value, digits: 0)
        }
    }

    private func caption(for point: (day: Date, value: Double)?, isSelection: Bool, line: [Date: Double]) -> String {
        guard let point else { return "Noch kein Wert" }
        let day = point.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(ExplorerFormat.locale))
        guard isSelection else { return point.day == today ? "Heute" : "Zuletzt \(day)" }
        let mean = line[point.day].map { " · \(metric.lineTitle) \(metric.format($0))" } ?? ""
        return day + mean
    }

    @ViewBuilder
    private func chip(_ assessment: MetricAssessment) -> some View {
        switch assessment.status {
        case .available(let deviation):
            StatusChip(text: deviation.band.shortTitle, tint: assessment.impact?.tint ?? .gray)
        case .insufficientData:
            StatusChip(text: "Norm im Aufbau", tint: .gray)
        case .missingValue:
            EmptyView()
        }
    }
}

private struct InfoRow: View {
    let metric: TrendMetric

    var body: some View {
        Label {
            Text(metric.source + (metric.baseline == nil ? "" : " Normbereich: deine letzten 30 Tage (Median ± Streuung)."))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
}
