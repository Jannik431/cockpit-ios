import SwiftUI

/// Debug view: lists which Apple Health data actually arrives, from which source, how often and with which gaps.
struct HealthExplorerView: View {
    @State private var model = HealthExplorerModel()

    var body: some View {
        content
            .navigationTitle("Werte aus Apple Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.state == .loaded {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: model.report) {
                            Label("Bericht teilen", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .task { await model.start() }
            .refreshable { await model.load() }
            .onChange(of: model.rangeDays) {
                Task { await model.load() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            loadingView

        case .loading where model.summaries.isEmpty:
            loadingView

        case .unavailable:
            ContentUnavailableView(
                "Apple Health nicht verfügbar",
                systemImage: "heart.slash",
                description: Text("Auf diesem Gerät gibt es keine Health-Daten.")
            )

        case .needsAuthorization:
            ContentUnavailableView {
                Label("Apple Health verbinden", systemImage: "heart.text.square")
            } description: {
                Text("Cockpit liest Schlaf, HRV, Ruhepuls, Herzfrequenz und Workouts. Es schreibt nichts.")
            } actions: {
                Button("Zugriff erlauben") {
                    Task { await model.requestAccess() }
                }
                .buttonStyle(.primaryAction)
                .frame(maxWidth: 280)
            }

        case .failed(let message):
            ContentUnavailableView {
                Label("Apple Health nicht lesbar", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Erneut versuchen") {
                    Task { await model.start() }
                }
                .buttonStyle(.primaryAction)
                .frame(maxWidth: 280)
            }

        case .loading, .loaded:
            resultList
        }
    }

    private var loadingView: some View {
        ProgressView("Apple Health wird gelesen …")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultList: some View {
        List {
            Section {
                SegmentedTabs(options: HealthExplorerModel.rangeOptions.map { .init(value: $0, title: "\($0) Tage") },
                              selection: $model.rangeDays)
                .listRowInsets(EdgeInsets())
                .disabled(model.state == .loading)
            } footer: {
                if let loadedAt = model.loadedAt {
                    SectionNote("Stand \(ExplorerFormat.dateTime(loadedAt)). Zum Aktualisieren ziehen.")
                }
            }

            Section {
                ForEach(model.summaries) { summary in
                    NavigationLink {
                        MetricDetailView(summary: summary)
                    } label: {
                        MetricRow(summary: summary)
                    }
                }
            } footer: {
                SectionNote("Keine Daten? Lesezugriff prüfen: Health-App → Profil → Apps → Cockpit.")
            }
        }
        .listDesign()
        .overlay {
            if model.state == .loading {
                ProgressView()
            }
        }
    }
}

private struct MetricRow: View {
    let summary: MetricSummary

    var body: some View {
        HStack(spacing: Theme.m) {
            Image(systemName: summary.metric.systemImage)
                .foregroundStyle(Theme.primary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text(summary.metric.title)
                    .font(.bodyText)
                Text(subtitle)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if summary.hasMultipleSources {
                StatusText(text: "Mehrere Quellen", tone: .caution)
            }
        }
    }

    private var subtitle: String {
        guard summary.totalCount > 0 else { return "Keine Daten" }
        let sources = summary.sources.count == 1 ? "1 Quelle" : "\(summary.sources.count) Quellen"
        let covered = summary.days.count - summary.missingDays.count
        return "\(summary.totalCount) Werte · \(sources) · \(covered)/\(summary.days.count) Tage"
    }
}

#Preview {
    NavigationStack {
        HealthExplorerView()
    }
}
