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

    private enum PickTarget { case dailyExport, trainingLog }
    @State private var shareURL: URL?
    @State private var preview = ""

    var body: some View {
        List {
            Section {
                if let name = service.linkedFileName {
                    LabeledContent("Verknüpfte Datei", value: name)
                    if let last = service.lastExport {
                        LabeledContent("Zuletzt geschrieben", value: last.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button("Jetzt aktualisieren", systemImage: "arrow.triangle.2.circlepath") {
                        service.exportIfLinked(context: context)
                        refreshPreview()
                    }
                    Button("Andere Datei verknüpfen", systemImage: "link") { pick(.dailyExport) }
                    Button("Verknüpfung lösen", systemImage: "link.badge.plus", role: .destructive) { service.unlink() }
                } else {
                    Button("Datei verknüpfen …", systemImage: "link") { pick(.dailyExport) }
                }
                if let error = service.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(StatusTone.caution.text)
                        .font(.detail)
                }
            } header: {
                Text("Automatischer Export")
            } footer: {
                Text("Die App überschreibt die verknüpfte Datei nach jedem gespeicherten Check-in, jeder erfassten Einheit und beim Öffnen. Sie enthält immer alle Tage.")
            }

            Section {
                if let name = logService.linkedFileName {
                    LabeledContent("Verknüpfte Datei", value: name)
                    if let last = logService.lastExport {
                        LabeledContent("Zuletzt geschrieben", value: last.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button("Jetzt aktualisieren", systemImage: "arrow.triangle.2.circlepath") {
                        logService.exportIfLinked(context: context)
                    }
                    Button("Fehlende Einträge aus der Datei holen", systemImage: "arrow.down.doc") {
                        Task {
                            await logService.restore(context: context)
                            logService.exportIfLinked(context: context)
                        }
                    }
                    Button("Andere Datei verknüpfen", systemImage: "link") { pick(.trainingLog) }
                    Button("Verknüpfung lösen", systemImage: "link.badge.plus", role: .destructive) { logService.unlink() }
                } else {
                    Button("training_log.csv verknüpfen …", systemImage: "link") { pick(.trainingLog) }
                }
                if let restore = logService.lastRestore {
                    Label(restore, systemImage: "checkmark.circle")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let error = logService.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(StatusTone.caution.text)
                        .font(.detail)
                }
                if let logShareURL {
                    ShareLink(item: logShareURL) {
                        Label("Trainingslog teilen …", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Trainingslog")
            } footer: {
                Text("Eine Zeile pro eingetragener Übung. Die App schreibt die Datei nach jeder gespeicherten Übung neu, aber nie mit weniger Zeilen, als darin stehen. Beim Verknüpfen übernimmt sie Einträge aus der Datei, die in der App fehlen, etwa nach einer Neuinstallation.")
            }

            Section("Einmal einrichten") {
                Label("Unten „Datei teilen“ → „In Dateien sichern“ → Google Drive → Ordner „Trainingsplanung“.", systemImage: "1.circle")
                Label("Oben „Datei verknüpfen“ und genau diese Datei auswählen.", systemImage: "2.circle")
                Label("Prüfen: In Google Drive muss sich die Datei nach „Jetzt aktualisieren“ ändern.", systemImage: "3.circle")
            }
            .font(.bodyText)

            Section {
                if let shareURL {
                    ShareLink(item: shareURL) {
                        Label("Datei teilen …", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Von Hand")
            } footer: {
                Text("Exportdateien enthalten Gesundheitsdaten. Nur bewusst teilen.")
            }

            Section("Vorschau") {
                Text(preview.isEmpty ? "–" : preview)
                    .font(.detail.monospaced())
                    .textSelection(.enabled)
            }

            Section("Regeln") {
                Text("Leer = nicht erfasst, nie 0. Dezimalpunkt, Datum JJJJ-MM-TT, eine Zeile pro Tag.")
                Text("schlaf_h ist die Nacht, die am Morgen dieses Tages endet. hrv_rmssd_ms kommt nur aus dem Zepp-Feld (RMSSD), nie aus Apple Health.")
                Text("knie_belastung, schulter_belastung und ellenbogen_belastung = höchster Wert der Einheiten des Tages. handball_belastung aus dem RPE: bis 4 leicht, 5–6 mittel, ab 7 hart. trainingslast_au = Summe RPE × Minuten der Einheiten mit RPE.")
                Text("krank = 1 schon bei leichten Anzeichen. kaffee = 0/1, die Uhrzeit nur bei 1.")
                Text("einheit_n/minuten_n/rpe_n = Einheiten des Tages nach Startzeit (ab der 4. Einheit hinten angehängt). muskelkater und stress = 1–7, 1 = gering, 7 = stark. symptome/symptome_zeit = keine bei krank = 0. einschlafzeit = Einschlafen am Abend dieses Tages. hrv_messart = Zepp. fieber aus den Symptomen. kaffee_tassen = alle Koffein-Getränke.")
            }
            .font(.detail)
            .foregroundStyle(Theme.textSecondary)
        }
        .navigationTitle("Export")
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
