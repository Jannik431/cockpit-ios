import SwiftUI

/// What a finished training shows: every exercise entered that day (also from sessions that were not
/// planned for it), total time of the day's trainings, sets, weight moved, best values, next-time increases,
/// and whether the session load still has to be entered by hand.
nonisolated struct WorkoutSummary: Identifiable, Sendable, Equatable {
    struct Exercise: Sendable, Equatable, Identifiable {
        let id: String
        let unit: String
        let name: String
        /// "120 kg · 5/4 · RIR 1", "entfallen".
        let detail: String
        /// Load × reps; `nil` for exercises without a load.
        let volumeKg: Double?
        let isBest: Bool
        let skipped: Bool
    }

    /// The finished session (for the session log).
    let sessionID: String
    let unit: String
    let title: String
    let day: Date
    /// Start and active time of the finished session; `nil` if its timer never ran.
    let startedAt: Date?
    let sessionDuration: TimeInterval?
    /// All trainings of the day together.
    let totalDuration: TimeInterval?
    /// Units of the day in the order they were trained.
    let units: [String]
    let exercises: [Exercise]
    let sets: Int
    /// Sum of load × reps over all kg exercises of the day.
    let volumeKg: Double
    /// e.g. "Trap Bar · Top-Set: 122,5 kg (+2,5)".
    let increases: [String]
    /// No watch workout covers the training: the session load must be entered by hand.
    let needsManualLoad: Bool

    var id: String { sessionID + "|\(day.timeIntervalSince1970)" }
    var doneCount: Int { exercises.filter { !$0.skipped }.count }

    /// - Parameters:
    ///   - rows: all entries (any day); the summary takes those of `day` and compares e1RM with earlier ones.
    ///   - totalDuration: active time of all trainings of `day`.
    static func make(session: PlanSession, plan: PlanDocument, rows: [TrainingLogRow], day: Date, workout: ActiveWorkout?,
                     totalDuration: TimeInterval?, coveredByWatch: Bool, calendar: Calendar = .current) -> WorkoutSummary {
        let day = LocalDay.start(of: day, calendar: calendar)
        let dayRows = rows.filter { LocalDay.start(of: $0.day, calendar: calendar) == day }
            .sorted { $0.recordedAt < $1.recordedAt }
        let earlier = rows.filter { LocalDay.start(of: $0.day, calendar: calendar) < day }
        let items = Dictionary(plan.weeks.flatMap(\.sessions).flatMap(\.items).map { ($0.id, $0) },
                               uniquingKeysWith: { first, _ in first })

        var exercises: [Exercise] = []
        var increases: [String] = []
        var sets = 0
        var volume = 0.0
        for row in dayRows {
            let skipped = row.status == .skipped
            let isKg = row.measure == PlanMeasure.kg.rawValue
            let rowVolume = isKg && !skipped ? (row.value ?? 0) * Double(row.reps.reduce(0, +)) : nil
            let previousBest = earlier.filter { $0.exerciseID == row.exerciseID && $0.role == row.role }.compactMap(\.e1rm).max()
            let isBest = !skipped && row.e1rm.map { e1rm in previousBest.map { e1rm > $0 } ?? false } ?? false
            let name = [row.exerciseName, PlanFormat.roleTitle(row.role)].compactMap { $0 }.joined(separator: " · ")
            exercises.append(Exercise(id: row.sessionID + row.itemID, unit: row.unit, name: name,
                                      detail: ExerciseEntryLogic.summary(row), volumeKg: rowVolume, isBest: isBest,
                                      skipped: skipped))
            if !skipped { sets += row.setsDone ?? 0 }
            volume += rowVolume ?? 0

            if !skipped, isKg, let item = items[row.itemID],
               case .increase(let value, let step)? = TrainingLog.advice(progression: item.progression, value: row.value,
                                                                           reps: row.reps, rir: row.rirLastSet,
                                                                           targetSets: item.sets) {
                increases.append("\(name): \(ExerciseEntryLogic.weight(value)) kg (+\(ExerciseEntryLogic.weight(step)))")
            }
        }

        var units: [String] = []
        for row in dayRows where !units.contains(row.unit) { units.append(row.unit) }
        if units.isEmpty { units = [session.unit] }

        return WorkoutSummary(
            sessionID: session.id, unit: session.unit, title: session.title, day: day,
            startedAt: workout?.startedAt, sessionDuration: workout?.elapsed(), totalDuration: totalDuration,
            units: units, exercises: exercises, sets: sets, volumeKg: volume, increases: increases,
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
            hero(tint: tint)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                if let duration = summary.totalDuration {
                    stat("Gesamtzeit", WorkoutFormat.minutes(duration), "timer")
                }
                stat("Bewegt", volumeText(summary.volumeKg), "scalemass.fill")
                stat("Übungen", "\(summary.doneCount)", "list.bullet")
                stat("Sätze", "\(summary.sets)", "square.stack.3d.up.fill")
            }

            if !summary.exercises.isEmpty {
                exerciseList(tint: tint)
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

    private func hero(tint: Color) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.gradient)
                    .frame(width: 84, height: 84)
                    .shadow(color: tint.opacity(0.4), radius: 16, y: 6)
                Image(systemName: "flag.checkered")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .symbolEffect(.bounce, value: summary.id)
            Text("Training beendet")
                .font(.title.weight(.bold))
            HStack(spacing: 6) {
                ForEach(summary.units, id: \.self) { UnitBadge(unit: $0) }
                Text(summary.day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(ExplorerFormat.locale)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private func exerciseList(tint: Color) -> some View {
        let showUnits = summary.units.count > 1
        return VStack(alignment: .leading, spacing: 0) {
            Label("Übungen", systemImage: "dumbbell.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.bottom, 8)
            ForEach(summary.exercises) { exercise in
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: exercise.skipped ? "xmark.circle" : "checkmark.circle.fill")
                        .foregroundStyle(exercise.skipped ? Color.secondary : Color.green)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if showUnits { UnitBadge(unit: exercise.unit) }
                            Text(exercise.name)
                                .font(.subheadline.weight(.medium))
                                .strikethrough(exercise.skipped)
                        }
                        Text(exercise.detail)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        if let volume = exercise.volumeKg, volume > 0 {
                            Text(volumeText(volume))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                        if exercise.isBest {
                            Label("Bestwert", systemImage: "trophy.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.yellow)
                        }
                    }
                }
                .padding(.vertical, 8)
                .opacity(exercise.skipped ? 0.6 : 1)
                if exercise.id != summary.exercises.last?.id { Divider() }
            }
        }
        .card()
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
        } else if summary.sessionDuration != nil {
            Label("Die Belastungsabfrage kommt 30 Minuten nach dem Uhr-Workout.", systemImage: "applewatch")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// "980 kg", "4,2 t".
    private func volumeText(_ kg: Double) -> String {
        kg >= 1000 ? "\(ExerciseEntryLogic.weight((kg / 100).rounded() / 10)) t" : "\(Int(kg.rounded())) kg"
    }

    private func stat(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
