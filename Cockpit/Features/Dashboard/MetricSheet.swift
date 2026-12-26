import SwiftUI

/// One value of the day in detail: last days or sleep stages, norm, and the way to the history.
struct MetricSheet: View {
    let metric: BaselineMetric
    let day: Date
    let days: [DailyMetrics]
    let entries: [QuestionnaireEntry]
    let openHistory: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.m) {
                    tile
                    NavigationLink("So wird verglichen") { MethodView() }
                        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                }
                .padding(.horizontal, Theme.l)
                .padding(.bottom, Theme.l)
            }
            .background(Theme.screenBackground)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ActionBar {
                    Button("Verlauf ansehen", action: openHistory)
                        .buttonStyle(.primaryAction)
                }
            }
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(ExplorerFormat.locale)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var tile: some View {
        let night = days.first { $0.day == day }
        switch metric {
        case .sleep:
            SleepTile(assessment: assessment(.sleep), night: night)
        case .hrv, .zeppRMSSD:
            HRVTile(apple: model(.hrv),
                    zepp: MetricTileModel.make(.zeppRMSSD, on: day, values: TrendMetric.zeppHRV.values(days: [], entries: entries)),
                    appleDetail: appleDetail(night))
        case .restingHR:
            MetricTile(model: model(.restingHR))
        }
    }

    private func model(_ metric: BaselineMetric) -> MetricTileModel {
        MetricTileModel.make(metric, on: day, values: DailyMetrics.values(for: metric, from: days))
    }

    private func assessment(_ metric: BaselineMetric) -> MetricAssessment {
        BaselineCalculator.assess(metric, on: day, values: DailyMetrics.values(for: metric, from: days))
    }

    private func appleDetail(_ night: DailyMetrics?) -> String? {
        guard let count = night?.hrvSamples.count, count > 0 else { return nil }
        return "SDNN aus Apple Health, Mittel aus \(count) \(count == 1 ? "Wert" : "Werten") der Nacht"
    }
}

extension TrendMetric {
    init(baseline: BaselineMetric) {
        switch baseline {
        case .sleep: self = .sleep
        case .hrv: self = .appleHRV
        case .zeppRMSSD: self = .zeppHRV
        case .restingHR: self = .restingHR
        }
    }
}
