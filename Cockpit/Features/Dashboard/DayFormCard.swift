import SwiftUI

/// "Tagesform" on the daily card: level in words, a short hint and the signals that are off.
struct DayFormCard: View {
    let form: DayForm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Tagesform", systemImage: "gauge.with.needle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)

            HStack(alignment: .center, spacing: 14) {
                LevelGauge(level: form.level)
                    .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(form.level.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(form.level.tint)
                    Text(form.level.hint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if form.signals.isEmpty {
                Label("Alle Werte im üblichen Bereich", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.green)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(form.signals) { signal in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(signal.strength == .clear ? Color.red : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(signal.text)
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Four segments, filled up to the level (ready = all green).
private struct LevelGauge: View {
    let level: DayFormLevel

    var body: some View {
        ZStack {
            ForEach(DayFormLevel.allCases, id: \.self) { step in
                let start = 0.125 + Double(step.rawValue) * 0.1875
                Circle()
                    .trim(from: start + 0.01, to: start + 0.1875 - 0.01)
                    .stroke(step == level ? step.tint : step.tint.opacity(0.2),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(90))
            }
            Image(systemName: level.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(level.tint)
        }
    }
}

extension DayFormLevel {
    var tint: Color {
        switch self {
        case .ready: .green
        case .normal: .teal
        case .easy: .orange
        case .rest: .red
        }
    }

    var symbol: String {
        switch self {
        case .ready: "bolt.fill"
        case .normal: "checkmark"
        case .easy: "tortoise.fill"
        case .rest: "bed.double.fill"
        }
    }

    /// Hint only; the plan rules decide.
    var hint: String {
        switch self {
        case .ready: "Nichts auffällig. Training wie geplant."
        case .normal: "Kleine Abweichungen. Training wie geplant, auf das Gefühl achten."
        case .easy: "Mehrere Signale auffällig. Eher locker angehen, z. B. RIR +1 und Optionales weglassen."
        case .rest: "Deutliche Signale. Schonen; bei Krankheit oder roter Ampel gelten die Regeln aus dem Plan."
        }
    }
}

/// "Kraftform" in Trends: per main lift the latest e1RM as a share of the best and its trend.
struct PerformanceCard: View {
    let lifts: [PerformanceForm.Lift]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Kraftform", systemImage: "dumbbell.fill", tint: SessionKind.gym.tint)
            if lifts.isEmpty {
                Text("Erscheint, sobald eine Übung mindestens zweimal mit Gewicht, Wdh und RIR eingetragen ist.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(lifts) { lift in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(lift.name)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(Int((lift.shareOfBest * 100).rounded())) %")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                            if let trend = lift.trend {
                                Image(systemName: trend.symbol)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(trend.tint)
                            }
                        }
                        ProgressView(value: min(lift.shareOfBest, 1))
                            .tint(lift.shareOfBest >= 0.999 ? Color.yellow : SessionKind.gym.tint)
                        Text("e1RM \(ExerciseEntryLogic.weight(lift.latest)) kg · Bestwert \(ExerciseEntryLogic.weight(lift.best)) kg · \(lift.lastDay.formatted(.dateTime.day().month(.twoDigits).locale(ExplorerFormat.locale)))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Prozent = letzter e1RM im Verhältnis zum Bestwert. Pfeil = Schnitt der letzten zwei gegen die zwei davor.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .card()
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

    var tint: Color {
        switch self {
        case .up: .green
        case .flat: .secondary
        case .down: .orange
        }
    }
}
