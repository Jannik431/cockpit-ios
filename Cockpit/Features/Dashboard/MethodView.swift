import SwiftUI

/// Explains how the norm and the bands are computed (spec: thresholds must be transparent).
struct MethodView: View {
    var body: some View {
        List {
            Section("Deine Norm") {
                Text("Median der \(BaselineCalculator.normWindowDays) Tage *vor* heute. Der heutige Wert zählt nicht mit. Eine Norm gibt es ab \(BaselineCalculator.minimumNormValues) Tagen mit Wert.")
                Text("Das farbige Band in der 10-Tage-Grafik zeigt den Normbereich, die gestrichelte Linie den Median. Jeder Punkt ist gegen die Norm seines eigenen Tages eingeordnet.")
            }

            Section("Abweichung") {
                Text("Robuster z-Wert: (Wert − Median) / (1,4826 × MAD). MAD ist die mittlere absolute Abweichung vom Median, einzelne Ausreißer verschieben sie kaum.")
                Text("HRV wird logarithmiert verglichen, weil sie sich eher prozentual verändert.")
                Text("„7 Tage“ ist der Median der letzten \(BaselineCalculator.shortWindowDays) Tage inklusive heute im Vergleich zur Norm.")
            }

            Section {
                LabeledContent("im Normbereich", value: "|z| < 1")
                LabeledContent("leicht darüber/darunter", value: "1 ≤ |z| < 2")
                LabeledContent("deutlich darüber/darunter", value: "|z| ≥ 2")
            } header: {
                Text("Einordnung")
            }

            Section {
                bandRow("im Normbereich oder günstige Richtung", tone: Impact.good.tone)
                bandRow("leicht oder deutlich ungünstig, das Wort steht dabei", tone: Impact.caution.tone)
            } header: {
                Text("Farben")
            } footer: {
                SectionNote("Als günstig gilt: mehr Schlaf, höhere HRV, niedrigerer Ruhepuls. Das ist eine Faustregel zur Orientierung, keine Bewertung deiner Gesundheit.")
            }

            Section {
                Text("Fehlende Tage bleiben Lücken und werden nicht aufgefüllt.")
                Text("Cockpit trifft keine medizinischen Aussagen. Bei starken oder anhaltenden Beschwerden: Arzt oder Physio, nicht die App.")
            }
        }
        .listDesign()
        .navigationTitle("So wird verglichen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bandRow(_ text: String, tone: StatusTone) -> some View {
        HStack(spacing: Theme.s) {
            Circle().fill(tone.mark).frame(width: 8, height: 8)
            Text(text).font(.bodyText)
        }
    }
}
