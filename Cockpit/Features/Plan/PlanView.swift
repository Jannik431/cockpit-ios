import SwiftUI

/// The plan file: pick the newest one in the cloud folder, the app keeps a local copy; earlier plans can be reactivated.
struct PlanView: View {
    @State private var store = PlanStore.shared
    @State private var showImporter = false

    var body: some View {
        List {
            Section {
                if let plan = store.current {
                    LabeledContent("Datei", value: plan.fileName)
                    LabeledContent("Geladen", value: plan.importedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Geplant", value: plan.info.writtenAt ?? MetricsFormat.missing)
                    LabeledContent("Format", value: "Version \(plan.info.schemaVersion)")
                } else {
                    Text("Noch kein Plan geladen.")
                        .foregroundStyle(Theme.textSecondary)
                }
                Button("Plan laden", systemImage: "square.and.arrow.down") { showImporter = true }
            } header: {
                Text("Aktueller Plan")
            } footer: {
                SectionNote("Durchsuchen → Google Drive → neueste plan_….json wählen. Die App behält eine Kopie, auch ohne Netz.")
            }

            if let decodeError = store.decodeError {
                Section("Plan nicht lesbar") {
                    Text(decodeError).foregroundStyle(StatusTone.critical.text)
                }
            }

            if let plan = store.current, let data = store.data(of: plan) {
                Section("Inhalt (Anfang)") {
                    Text(String(decoding: data.prefix(800), as: UTF8.self))
                        .font(.detail.monospaced())
                        .textSelection(.enabled)
                }
            }

            if store.plans.count > 1 {
                Section("Frühere Pläne") {
                    ForEach(store.plans.filter { $0.fileName != store.currentFileName }) { plan in
                        Button {
                            store.makeCurrent(plan)
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.xs) {
                                Text(plan.fileName)
                                Text("geladen \(plan.importedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.detail)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listDesign()
        .navigationTitle("Trainingsplan")
        .navigationBarTitleDisplayMode(.inline)
        .planImporter(isPresented: $showImporter)
    }
}
