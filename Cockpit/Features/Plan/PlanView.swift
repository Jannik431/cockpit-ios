import SwiftUI
import UniformTypeIdentifiers

/// Loading the training plan: pick the newest plan file in the cloud folder once, the app keeps a local copy.
/// The daily card shows today's part of it.
struct PlanView: View {
    @State private var store = PlanStore.shared
    @State private var showImporter = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                if let plan = store.current {
                    LabeledContent("Datei", value: plan.fileName)
                    LabeledContent("Geladen", value: plan.importedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Geplant", value: plan.info.writtenAt ?? MetricsFormat.missing)
                    LabeledContent("Format", value: "Version \(plan.info.schemaVersion)")
                    if let document = store.currentDocument {
                        NavigationLink("Wochen ansehen") {
                            PlanWeekView(plan: document, today: LocalDay.logicalToday(), readiness: nil, done: { _ in [] })
                        }
                    }
                } else {
                    Text("Noch kein Plan geladen.")
                        .foregroundStyle(.secondary)
                }
                Button("Plan laden", systemImage: "square.and.arrow.down") { showImporter = true }
            } header: {
                Text("Aktueller Plan")
            } footer: {
                Text("Nach jeder Planung liegt eine neue Datei plan_….json im Drive-Ordner des Exports. Über „Plan laden“ → Durchsuchen → Google Drive die neueste wählen. Die App behält eine Kopie, der Plan ist also auch ohne Netz da.")
            }

            if let decodeError = store.decodeError {
                Section("Plan nicht lesbar") {
                    Text(decodeError).foregroundStyle(.red)
                }
            }

            if let error {
                Section("Fehler") {
                    Text(error).foregroundStyle(.red)
                }
            }

            if let plan = store.current, let data = store.data(of: plan) {
                Section("Inhalt (Anfang)") {
                    Text(String(decoding: data.prefix(800), as: UTF8.self))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }

            if store.plans.count > 1 {
                Section("Frühere Pläne") {
                    ForEach(store.plans.filter { $0.fileName != store.currentFileName }) { plan in
                        Button {
                            store.makeCurrent(plan)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plan.fileName)
                                Text("geladen \(plan.importedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Trainingsplan")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .data]) { result in
            switch result {
            case .success(let url):
                do {
                    try store.importPlan(from: url)
                    error = nil
                } catch let failure {
                    error = failure.localizedDescription
                }
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }
}
