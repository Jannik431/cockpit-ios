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
                    .padding(.horizontal, Theme.l)
                    .padding(.bottom, Theme.xl)
            }
            .background(Theme.screenBackground)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ActionBar {
                    if summary.needsManualLoad {
                        Button("Belastung eintragen", action: enterLoad)
                            .buttonStyle(.primaryAction)
                    } else {
                        Button("Fertig") { dismiss() }
                            .buttonStyle(.primaryAction)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    /// Without scroll view and navigation, so it can also be rendered for review.
    var content: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: Theme.s) {
                Text("Training beendet")
                    .font(.metric)
                    .foregroundStyle(Theme.text)
                HStack(spacing: Theme.s) {
                    ForEach(summary.units, id: \.self) { UnitBadge(unit: $0) }
                    Text(summary.day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(ExplorerFormat.locale)))
                        .font(.bodyText)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.bottom, Theme.xs)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.m), GridItem(.flexible())], spacing: Theme.m) {
                if let duration = summary.totalDuration {
                    stat("Gesamtzeit", WorkoutFormat.minutes(duration))
                }
                stat("Bewegt", volumeText(summary.volumeKg))
                stat("Übungen", "\(summary.doneCount)")
                stat("Sätze", "\(summary.sets)")
            }

            if summary.needsManualLoad {
                VStack(alignment: .leading, spacing: Theme.xs) {
                    Text("Noch kein Uhr-Workout")
                        .font(.cardTitle)
                        .foregroundStyle(Theme.text)
                    Text("Ohne Belastung fehlt das Training in der Wochenlast. Kommt es von der Uhr, fragt Cockpit 30 Minuten danach.")
                        .font(.bodyText)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .card()
            }

            if !summary.exercises.isEmpty { exerciseList }

            if !summary.increases.isEmpty {
                VStack(alignment: .leading, spacing: Theme.s) {
                    CardHeader(title: "Nächstes Mal steigern")
                    ForEach(summary.increases, id: \.self) { line in
                        Text(line)
                            .font(.bodyText)
                            .foregroundStyle(Theme.text)
                    }
                    Text("Die Wochenziele setzt weiter die Planung.")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                .card()
            }

            if !summary.needsManualLoad, summary.sessionDuration != nil {
                Text("Die Belastung fragt Cockpit 30 Minuten nach dem Uhr-Workout ab.")
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var exerciseList: some View {
        let showUnits = summary.units.count > 1
        return VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Übungen")
                .padding(.bottom, Theme.xs)
            ForEach(summary.exercises) { exercise in
                HStack(spacing: Theme.s) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(exercise.name)
                            .font(.bodyText)
                            .foregroundStyle(exercise.skipped ? Theme.textSecondary : Theme.text)
                            .strikethrough(exercise.skipped)
                        Text(exercise.detail.capitalizedFirst)
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: Theme.s)
                    VStack(alignment: .trailing, spacing: 0) {
                        if let volume = exercise.volumeKg, volume > 0 {
                            Text(volumeText(volume))
                                .font(.bodyText.weight(.semibold))
                                .foregroundStyle(Theme.text)
                        }
                        if exercise.isBest { StatusText(text: "Neuer Bestwert", tone: .good) }
                    }
                    if showUnits { UnitBadge(unit: exercise.unit) }
                }
                .frame(minHeight: 52)
                if exercise.id != summary.exercises.last?.id { Divider() }
            }
        }
        .card()
    }

    /// "980 kg", "4,2 t".
    private func volumeText(_ kg: Double) -> String {
        kg >= 1000 ? "\(ExerciseEntryLogic.weight((kg / 100).rounded() / 10)) t" : "\(Int(kg.rounded())) kg"
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.xs) {
            Text(title)
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.metric)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
