import SwiftUI

/// What a finished training shows: time, entries, sets, volume, next-time increases, and whether the session
/// load still has to be entered by hand.
nonisolated struct WorkoutSummary: Identifiable, Sendable, Equatable {
    let sessionID: String
    let unit: String
    let title: String
    let day: Date
    /// `nil` if the timer never ran (entries made afterwards).
    let startedAt: Date?
    let duration: TimeInterval?
    let entered: Int
    let total: Int
    let sets: Int
    /// Sum of load × reps over all kg exercises.
    let volumeKg: Double
    /// e.g. "Trap Bar · Top-Set: 122,5 kg (+2,5)".
    let increases: [String]
    /// No watch workout covers the training: the session load must be entered by hand.
    let needsManualLoad: Bool

    var id: String { sessionID }

    static func make(session: PlanSession, plan: PlanDocument, rows: [TrainingLogRow], workout: ActiveWorkout?,
                     coveredByWatch: Bool) -> WorkoutSummary {
        let sessionRows = rows.filter { $0.sessionID == session.id }
        let done = sessionRows.filter { $0.status != .skipped }
        let progress = PlanEvaluation.progress(of: session, rows: sessionRows)
        let volume = done.filter { $0.measure == PlanMeasure.kg.rawValue }
            .reduce(0.0) { sum, row in sum + (row.value ?? 0) * Double(row.reps.reduce(0, +)) }

        var increases: [String] = []
        for item in session.items {
            guard let row = done.first(where: { $0.itemID == item.id }), row.measure == PlanMeasure.kg.rawValue,
                  case .increase(let value, let step)? = TrainingLog.advice(progression: item.progression, value: row.value,
                                                                              reps: row.reps, rir: row.rirLastSet,
                                                                              targetSets: item.sets) else { continue }
            let name = [plan.exercise(item.exercise)?.name ?? item.exercise, PlanFormat.roleTitle(item.role)]
                .compactMap { $0 }.joined(separator: " · ")
            increases.append("\(name): \(ExerciseEntryLogic.weight(value)) kg (+\(ExerciseEntryLogic.weight(step)))")
        }

        return WorkoutSummary(
            sessionID: session.id, unit: session.unit, title: session.title, day: workout?.day ?? sessionRows.first?.day ?? .now,
            startedAt: workout?.startedAt, duration: workout?.elapsed(), entered: progress.entered, total: progress.total,
            sets: done.reduce(0) { $0 + ($1.setsDone ?? 0) }, volumeKg: volume, increases: increases,
            needsManualLoad: workout != nil && !coveredByWatch
        )
    }
}

struct WorkoutSummaryView: View {
    let summary: WorkoutSummary
    let enterLoad: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(.horizontal)
                    .padding(.bottom, 24)
            }
            .background(Theme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    /// Without scroll view and navigation, so it can also be rendered for review.
    var content: some View {
        let tint = SessionScales.kind(forPlanUnit: summary.unit).tint
        return VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(tint)
                            .symbolEffect(.bounce, value: summary.id)
                        Text("Training beendet")
                            .font(.title2.weight(.bold))
                        HStack(spacing: 8) {
                            UnitBadge(unit: summary.unit)
                            Text(summary.title)
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        if let duration = summary.duration {
                            stat("Dauer", WorkoutFormat.minutes(duration), "timer")
                        }
                        stat("Übungen", "\(summary.entered) von \(summary.total)", "list.bullet")
                        stat("Sätze", "\(summary.sets)", "square.stack.3d.up")
                        if summary.volumeKg > 0 {
                            stat("Volumen", "\(ExerciseEntryLogic.weight((summary.volumeKg / 100).rounded() / 10)) t", "scalemass")
                        }
                    }

                    if !summary.increases.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Nächstes Mal steigern", systemImage: "arrow.up.forward.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(tint)
                            ForEach(summary.increases, id: \.self) { line in
                                Text(line)
                                    .font(.subheadline)
                                    .monospacedDigit()
                            }
                            Text("Die Ziele der nächsten Woche setzt weiter die Planung.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }

                    loadCard(tint: tint)
        }
    }

    @ViewBuilder
    private func loadCard(tint: Color) -> some View {
        if summary.needsManualLoad {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "applewatch.slash")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Noch kein Uhr-Workout")
                            .font(.subheadline.weight(.semibold))
                        Text("Ohne Belastung (RPE) fehlt das Training in der Wochenlast. Mit der Uhr aufgezeichnet? Dann kommt die Abfrage wie gewohnt 30 Minuten nach dem Workout.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button(action: enterLoad) {
                    Text("Belastung jetzt eintragen")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                Button("Kommt von der Uhr") { dismiss() }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
            }
            .card()
        } else if summary.duration != nil {
            Label("Die Belastungsabfrage kommt 30 Minuten nach dem Uhr-Workout.", systemImage: "applewatch")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func stat(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
