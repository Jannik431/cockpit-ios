import SwiftData
import SwiftUI

/// Sections of the history tab; remembered, so values on "Heute" can lead to the right one.
enum HistorySection: String, CaseIterable {
    case load
    case body
    case strength

    static let storageKey = "history.section"

    var title: String {
        switch self {
        case .load: "Belastung"
        case .body: "Körper"
        case .strength: "Kraft"
        }
    }
}

/// Tab "Verlauf": training load, body values, strength.
struct HistoryView: View {
    @Query(sort: \HealthWorkout.start) private var workouts: [HealthWorkout]
    @Query(sort: \CompletedSession.start) private var sessions: [CompletedSession]
    @Query(sort: \QuestionnaireEntry.day) private var entries: [QuestionnaireEntry]
    @Query(sort: \DailyMetrics.day) private var days: [DailyMetrics]
    @Query private var exerciseLogs: [ExerciseLog]
    @AppStorage(HistorySection.storageKey) private var section: HistorySection = .load
    @AppStorage(TrendMetric.storageKey) private var metric: TrendMetric = .zeppHRV

    private static let options = HistorySection.allCases.map { SegmentedTabs<HistorySection>.Option(value: $0, title: $0.title) }

    var body: some View {
        let today = LocalDay.logicalToday()
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.m) {
                    SegmentedTabs(options: Self.options, selection: $section)
                    switch section {
                    case .load:
                        let loadEntries = TrainingData.loadEntries(workouts: workouts, logs: sessions)
                        LoadDashboard(entries: loadEntries, knee: TrainingData.kneePain(entries: entries, sessions: sessions),
                                      today: today, firstDay: loadEntries.map(\.day).min() ?? today)
                    case .body:
                        TrendsDashboard(days: days, entries: entries, today: today, metric: $metric)
                    case .strength:
                        StrengthDashboard(lifts: PerformanceForm.lifts(rows: exerciseLogs.map(\.row), today: today))
                    }
                }
                .padding(.horizontal, Theme.l)
                .padding(.bottom, Theme.xl)
            }
            .background(Theme.screenBackground)
            .navigationTitle("Verlauf")
        }
    }
}

/// Per main lift the latest e1RM as a share of the best and its trend.
struct StrengthDashboard: View {
    let lifts: [PerformanceForm.Lift]

    var body: some View {
        if lifts.isEmpty {
            EmptyStateCard(title: "Noch kein Kraftverlauf",
                           text: "Trage eine Übung zweimal mit Gewicht, Wiederholungen und RIR ein.")
        } else {
            VStack(alignment: .leading, spacing: Theme.l) {
                CardHeader(title: "Kraftform",
                           info: "Prozent: letzter e1RM im Verhältnis zum Bestwert. Pfeil: Schnitt der letzten zwei Einträge gegen die zwei davor.")
                ForEach(lifts) { row($0) }
            }
            .card()
        }
    }

    private func row(_ lift: PerformanceForm.Lift) -> some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.s) {
                Text(lift.name)
                    .font(.bodyText)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: Theme.s)
                if let trend = lift.trend {
                    Image(systemName: trend.symbol)
                        .font(.detail.weight(.semibold))
                        .foregroundStyle(trend.tone.text)
                        .accessibilityLabel(trend.title)
                }
                Text("\(Int((lift.shareOfBest * 100).rounded())) %")
                    .font(.cardTitle)
                    .foregroundStyle(Theme.text)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.primary).frame(width: proxy.size.width * min(lift.shareOfBest, 1))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            Text("e1RM \(ExerciseEntryLogic.weight(lift.latest)) kg · Bestwert \(ExerciseEntryLogic.weight(lift.best)) kg · \(lift.lastDay.formatted(.dateTime.day().month(.twoDigits).locale(ExplorerFormat.locale)))")
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

extension PerformanceForm.Trend {
    var symbol: String {
        switch self {
        case .up: "arrow.up.right"
        case .flat: "arrow.right"
        case .down: "arrow.down.right"
        }
    }

    var title: String {
        switch self {
        case .up: "steigend"
        case .flat: "gleich"
        case .down: "fallend"
        }
    }

    var tone: StatusTone {
        switch self {
        case .up: .good
        case .flat: .neutral
        case .down: .caution
        }
    }
}
