import SwiftUI

/// "Tagesform": level in words, a short hint and four segments (full = ready).
/// The reasons are one line, tapping lists them.
struct DayFormCard: View {
    /// `nil` until the morning check has enough answers.
    let form: DayForm?
    /// Answers still needed in a saved morning check, `nil` without one.
    var missingAnswers: Int?
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text("Tagesform")
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                Text(form?.level.title ?? "Noch offen")
                    .font(.metric)
                    .foregroundStyle(form?.level.tone.text ?? Theme.textSecondary)
                Text(form?.level.hint ?? openHint)
                    .font(.bodyText)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            SegmentBar(filled: form?.level.segments ?? 0, total: DayFormLevel.allCases.count,
                       color: form?.level.tone.mark ?? Theme.track)

            if let form, !form.signals.isEmpty { reasons(form) }
        }
        .card()
    }

    private var openHint: String {
        guard let missingAnswers, missingAnswers > 0 else { return "Kommt mit dem Morgen-Check." }
        return "Noch \(missingAnswers) \(missingAnswers == 1 ? "Antwort" : "Antworten") unter „Befinden“ im Morgen-Check."
    }

    private func reasons(_ form: DayForm) -> some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: Theme.s) {
                    Text(isExpanded ? "Gründe" : form.signals.map(\.text).joined(separator: " · ").unitsKeptTogether)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: Theme.s)
                    Image(systemName: "chevron.down")
                        .font(.detail.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .frame(minHeight: Theme.touch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.vertical, -Theme.xs)
            .accessibilityHint("Zeigt die Gründe einzeln")

            if isExpanded {
                ForEach(form.signals) { signal in
                    HStack {
                        Text(signal.text)
                            .font(.bodyText)
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: Theme.s)
                        Text(signal.strength == .clear ? "deutlich" : "leicht")
                            .font(.detail)
                            .foregroundStyle(signal.strength == .clear ? StatusTone.caution.text : Theme.textSecondary)
                    }
                }
            }
        }
    }
}

extension DayFormLevel {
    var tone: StatusTone {
        switch self {
        case .ready, .normal: .good
        case .easy: .caution
        case .rest: .critical
        }
    }

    /// Filled segments of four: full means fit.
    var segments: Int { DayFormLevel.allCases.count - rawValue }

    /// Hint only; the plan rules decide.
    var hint: String {
        switch self {
        case .ready: "Training wie geplant."
        case .normal: "Wie geplant, auf das Gefühl achten."
        case .easy: "RIR +1, Optionales weglassen."
        case .rest: "Kein hartes Training."
        }
    }
}
