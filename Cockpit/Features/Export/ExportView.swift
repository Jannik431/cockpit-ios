import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Link the export file once; afterwards the app keeps it up to date.
struct ExportView: View {
    @Environment(\.modelContext) private var context
    @State private var service = ExportService.shared
    @State private var logService = TrainingLogService.shared
    /// Which link the file picker is for.
    @State private var picking = false
    @State private var pickTarget = PickTarget.dailyExport
    @State private var logShareURL: URL?

    /// Link waiting for confirmation before it is removed.
    @State private var unlinking: PickTarget?

    private enum PickTarget { case dailyExport, trainingLog }
    @State private var shareURL: URL?
    @State private var preview = ""

    var body: some View {
        List {
            Section {
                linkState(name: service.linkedFileName, last: service.lastExport, error: service.lastError)
                if service.linkedFileName == nil {
                    Button("Datei verknüpfen", systemImage: "link") { pick(.dailyExport) }
                } else {
                    Button("Jetzt schreiben", systemImage: "arrow.triangle.2.circlepath") {
                        service.exportIfLinked(context: context)
                        refreshPreview()
                    }
                    Button("Andere Datei verknüpfen", systemImage: "link") { pick(.dailyExport) }
                    Button("Verknüpfung lösen", systemImage: "xmark", role: .destructive) { unlinking = .dailyExport }
                }
                if let shareURL {
                    ShareLink(item: shareURL) { Label("Datei teilen", systemImage: "square.and.arrow.up") }
                }
            } header: {
                Text("Tageswerte")
            } footer: {
                SectionNote("Eine Zeile pro Tag. Cockpit schreibt nach jedem Check-in, jeder Einheit und beim Öffnen.")
            }

            Section {
                linkState(name: logService.linkedFileName, last: logService.lastExport, error: logService.lastError)
                if logService.linkedFileName == nil {
                    Button("Datei verknüpfen", systemImage: "link") { pick(.trainingLog) }
                } else {
                    Button("Jetzt schreiben", systemImage: "arrow.triangle.2.circlepath") {
                        logService.exportIfLinked(context: context)
                    }
                    Button("Fehlende Einträge holen", systemImage: "arrow.down.doc") {
                        Task {
                            await logService.restore(context: context)
                            logService.exportIfLinked(context: context)
                        }
                    }
                    Button("Andere Datei verknüpfen", systemImage: "link") { pick(.trainingLog) }
                    Button("Verknüpfung lösen", systemImage: "xmark", role: .destructive) { unlinking = .trainingLog }
                }
                if let restore = logService.lastRestore {
                    Text(restore)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let logShareURL {
                    ShareLink(item: logShareURL) { Label("Datei teilen", systemImage: "square.and.arrow.up") }
                }
            } header: {
                Text("Trainingslog")
            } footer: {
                SectionNote("Eine Zeile pro Übung, nach jedem Satz geschrieben, nie mit weniger Zeilen als vorher. Beim Verknüpfen holt Cockpit fehlende Einträge aus der Datei.")
            }

            Section {
                Text("1. „Datei teilen“ → „In Dateien sichern“ → Google Drive, Ordner deiner Planung.")
                Text("2. „Datei verknüpfen“ und genau diese Datei wählen.")
                Text("3. „Jetzt schreiben“ und in Google Drive prüfen, ob sie sich ändert.")
            } header: {
                Text("Einmal einrichten")
            } footer: {
                SectionNote("Die Dateien enthalten Gesundheitsdaten. Nur bewusst teilen.")
            }

            Section {
                NavigationLink("Spalten und Vorschau") { ExportColumnsView(preview: preview) }
            }
        }
        .listDesign()
        .navigationTitle("Dateien für die Planung")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Verknüpfung lösen?", isPresented: Binding(get: { unlinking != nil }, set: { if !$0 { unlinking = nil } }),
               presenting: unlinking) { target in
            Button("Abbrechen", role: .cancel) {}
            Button("Lösen", role: .destructive) {
                switch target {
                case .dailyExport: service.unlink()
                case .trainingLog: logService.unlink()
                }
            }
        } message: { _ in
            Text("Die Datei bleibt, Cockpit schreibt sie nicht mehr.")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { result in
            guard case .success(let url) = result else { return }
            switch pickTarget {
            case .dailyExport:
                service.link(url)
                service.exportIfLinked(context: context)
            case .trainingLog:
                logService.link(url, context: context)
            }
            refreshPreview()
        }
        .onAppear(perform: refreshPreview)
    }

    /// Whether the file is linked, when it was last written, and what went wrong.
    @ViewBuilder
    private func linkState(name: String?, last: Date?, error: String?) -> some View {
        LabeledContent(name ?? "Nicht verknüpft") {
            if let last, name != nil { Text("Stand \(last.formatted(date: .abbreviated, time: .shortened))") }
        }
        if let error { HintRow(text: error, tone: .caution) }
    }

    private func pick(_ target: PickTarget) {
        pickTarget = target
        picking = true
    }

    private func refreshPreview() {
        let csv = service.csv(context: context)
        let lines = csv.split(separator: "\n")
        preview = ([lines.first].compactMap { $0 } + lines.suffix(3)).joined(separator: "\n")
        shareURL = try? service.temporaryFile(context: context)
        logShareURL = try? logService.temporaryFile(context: context)
    }
}

/// What the columns of the daily file mean, and its newest rows.
private struct ExportColumnsView: View {
    let preview: String

    var body: some View {
        List {
            Section("Letzte Zeilen") {
                Text(preview.isEmpty ? MetricsFormat.missing : preview)
                    .font(.detail.monospaced())
                    .textSelection(.enabled)
            }
            Section("Allgemein") {
                Text("Leer heißt nicht erfasst, nie 0. Dezimalpunkt, Datum JJJJ-MM-TT.")
                Text("einheit_n, minuten_n, rpe_n: Einheiten nach Startzeit, ab der vierten hinten angehängt.")
                Text("trainingslast_au: Summe aus RPE × Minuten.")
            }
            Section("Schlaf und HRV") {
                Text("schlaf_h: Nacht, die am Morgen dieses Tages endet. einschlafzeit: am Abend dieses Tages.")
                Text("hrv_rmssd_ms: nur aus dem Zepp-Feld, nie aus Apple Health.")
            }
            Section("Beschwerden und Befinden") {
                Text("knie_belastung, schulter_belastung, ellenbogen_belastung: höchster Wert der Einheiten des Tages.")
                Text("handball_belastung aus dem RPE: bis 4 leicht, 5–6 mittel, ab 7 hart.")
                Text("muskelkater und stress: 1 gering, 7 stark.")
                Text("krank: 1 schon bei leichten Anzeichen. symptome und symptome_zeit: „keine“ bei krank = 0. fieber aus den Symptomen.")
                Text("kaffee: 0 oder 1, Uhrzeit nur bei 1. kaffee_tassen: alle Koffein-Getränke.")
            }
        }
        .listDesign()
        .navigationTitle("Spalten und Vorschau")
        .navigationBarTitleDisplayMode(.inline)
    }
}
