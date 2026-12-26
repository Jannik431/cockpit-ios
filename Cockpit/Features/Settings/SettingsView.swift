import SwiftUI

/// Everything that is not part of the day: export, stored data, explanations, diagnostics.
struct SettingsView: View {
    var body: some View {
        List {
            Section("Export") {
                NavigationLink { ExportView() } label: { Label("Dateien für die Planung", systemImage: "square.and.arrow.up") }
            }

            Section("Daten") {
                NavigationLink { StoredDaysView() } label: { Label("Gespeicherte Tage", systemImage: "calendar") }
                NavigationLink { HealthExplorerView() } label: { Label("Werte aus Apple Health", systemImage: "heart.text.square") }
            }

            Section("Hilfe") {
                NavigationLink { MethodView() } label: { Label("So wird verglichen", systemImage: "info.circle") }
                NavigationLink { DiagnosticsView() } label: { Label("Diagnose", systemImage: "wrench.and.screwdriver") }
            }
        }
        .listDesign()
        .navigationTitle("Einstellungen")
        .toolbar(.visible, for: .navigationBar)
    }
}

/// Checks whether tapping a notification opens the right form.
struct DiagnosticsView: View {
    @State private var log = DiagnosticsLog.shared
    @State private var confirmsClearing = false

    var body: some View {
        List {
            Section {
                Button("Test-Mitteilung senden", systemImage: "bell.badge") {
                    Task { await NotificationRouter.shared.sendTestNotification() }
                }
            } footer: {
                SectionNote("Kommt nach 5 Sekunden. iPhone sperren, Mitteilung antippen: Der Morgen-Check öffnet sich.")
            }

            Section("Protokoll") {
                if log.lines.isEmpty {
                    Text("Noch keine Einträge")
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(Array(log.lines.reversed().prefix(20).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.detail.monospaced())
                            .textSelection(.enabled)
                    }
                    Button("Protokoll leeren", role: .destructive) { confirmsClearing = true }
                }
            }
        }
        .listDesign()
        .navigationTitle("Diagnose")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Protokoll leeren?", isPresented: $confirmsClearing) {
            Button("Abbrechen", role: .cancel) {}
            Button("Leeren", role: .destructive) { log.clear() }
        }
    }
}
