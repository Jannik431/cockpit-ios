import SwiftData
import SwiftUI

/// Full-screen training mode for one planned session: exercises as cards, sets ticked off one by one,
/// rest timer after each set, training timer in the title bar. Entries are saved as soon as a set is ticked.
struct WorkoutView: View {
    let session: PlanSession
    let plan: PlanDocument
    /// Day for new entries.
    let day: Date
    let readiness: PlanReadiness?
    /// Called after "Training beenden" with the finished training (nil if the timer never ran).
    var onFinish: (ActiveWorkout?) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var logs: [ExerciseLog]
    @State private var tracker = WorkoutTracker.shared
    @State private var logService = TrainingLogService.shared
    @State private var expanded: String?
    @State private var confirmFinish = false
    @State private var restFinished = 0

    private var sessionLogs: [String: ExerciseLog] {
        var result: [String: ExerciseLog] = [:]
        for log in logs where log.sessionID == session.id {
            // Prefer the entry of this day, otherwise the latest one (session split over several days).
            if let current = result[log.itemID], current.day == day || current.day > log.day && log.day != day { continue }
            result[log.itemID] = log
        }
        return result
    }

    private var loggable: [PlanItem] { session.items.filter { !$0.isDropped } }
    private var current: ActiveWorkout? { tracker.workout(for: session.id) }

    var body: some View {
        let entries = sessionLogs
        let history = logs.filter { $0.sessionID != session.id }.map(\.row)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(entries: entries)

                    ForEach(session.items) { item in
                        let exercise = plan.exercise(item.exercise)
                        if item.isDropped {
                            PlanItemRow(item: item, exercise: exercise, readiness: nil)
                                .padding(.horizontal, 4)
                        } else {
                            ExerciseCard(
                                item: item,
                                exercise: exercise,
                                session: session,
                                day: day,
                                order: session.items.firstIndex(of: item) ?? 0,
                                existing: entries[item.id],
                                last: ExerciseEntryLogic.last(exerciseID: item.exercise, role: item.role, before: day, in: history),
                                previous: history.filter { $0.exerciseID == item.exercise && $0.role == item.role && $0.day < day },
                                readiness: readiness,
                                isExpanded: expanded == item.id,
                                toggle: { withAnimation(.snappy) { expanded = expanded == item.id ? nil : item.id } },
                                setDone: { done, complete in setDone(item, done: done, complete: complete) }
                            )
                            .id(item.id)
                        }
                    }

                    if let error = logService.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    } else if !logService.isLinked {
                        Label("Log-Datei noch nicht verknüpft: Daten → Export.", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        confirmFinish = true
                    } label: {
                        Label("Training beenden", systemImage: "flag.checkered")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(session.kind.tint)
                    .padding(.top, 8)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .tint(session.kind.tint)
            .background(Theme.screenBackground)
            .safeAreaInset(edge: .bottom) { restBar }
            .navigationTitle(session.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Schließen", systemImage: "chevron.down") { dismiss() }
                }
                // The decimal pad has no return key.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .confirmationDialog(finishTitle(entries: entries), isPresented: $confirmFinish, titleVisibility: .visible) {
                let open = openItems(entries: entries)
                if open.isEmpty {
                    Button("Beenden") { finish(skipping: []) }
                } else {
                    Button("Offene als entfallen markieren") { finish(skipping: open) }
                    Button("Offen lassen, später weiter") { finish(skipping: []) }
                }
            }
            .task(id: current?.restEndsAt) { await waitForRestEnd() }
            .sensoryFeedback(.warning, trigger: restFinished)
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                if expanded == nil { expanded = loggable.first { entries[$0.id] == nil }?.id ?? loggable.first?.id }
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    // MARK: - Header and timers

    private func header(entries: [String: ExerciseLog]) -> some View {
        WorkoutHero(session: session,
                    progress: PlanEvaluation.progress(of: session, rows: entries.values.map(\.row)),
                    workout: current,
                    start: { tracker.start(session, day: day) },
                    pause: { tracker.pause(session.id) })
    }

    @ViewBuilder
    private var restBar: some View {
        if let active = current, active.isRunning, let end = active.restEndsAt {
            RestBar(end: end, total: active.restSeconds ?? WorkoutTracker.defaultRest, tint: session.kind.tint,
                    extend: { tracker.extendRest(session.id, by: $0) }, skip: { tracker.skipRest(session.id) })
        }
    }

    private func waitForRestEnd() async {
        guard let end = current?.restEndsAt else { return }
        let seconds = end.timeIntervalSinceNow
        if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
        guard !Task.isCancelled else { return }
        restFinished += 1
        tracker.restEnded(session.id, at: end)
    }

    // MARK: - Actions

    /// After a ticked set: start the training timer, then either switch to the superset partner or rest.
    private func setDone(_ item: PlanItem, done: Int, complete: Bool) {
        tracker.start(session, day: day)
        let entries = sessionLogs
        if let superset = item.superset,
           let partner = loggable.first(where: { $0.id != item.id && $0.superset == superset }),
           (entries[partner.id]?.reps.count ?? 0) < done, entries[partner.id]?.logStatus != .skipped {
            withAnimation(.snappy) { expanded = partner.id }
            return
        }
        let next: PlanItem? = complete ? loggable.first { $0.id != item.id && entries[$0.id] == nil } : item
        if complete, let next { withAnimation(.snappy) { expanded = next.id } }
        let rest = item.superset.flatMap { superset in
            loggable.filter { $0.superset == superset }.compactMap(\.restS).max()
        } ?? item.restS ?? WorkoutTracker.defaultRest
        tracker.startRest(session.id, seconds: rest, next: next.map { plan.exercise($0.exercise)?.name ?? $0.exercise })
    }

    private func openItems(entries: [String: ExerciseLog]) -> [PlanItem] {
        loggable.filter { entries[$0.id] == nil }
    }

    private func finishTitle(entries: [String: ExerciseLog]) -> String {
        let open = openItems(entries: entries).count
        return open == 0 ? "Training beenden?" : "\(open) Übungen noch offen"
    }

    private func finish(skipping open: [PlanItem]) {
        for item in open {
            let exercise = plan.exercise(item.exercise)
            let log = ExerciseLog(day: day, planUnit: session.unit, sessionID: session.id, itemID: item.id,
                                  order: session.items.firstIndex(of: item) ?? 0, exerciseID: item.exercise,
                                  exerciseName: exercise?.name ?? item.exercise,
                                  measure: (exercise?.measureKind ?? .kg).rawValue, status: .skipped)
            log.applyPlan(item, exercise: exercise)
            log.setsDone = 0
            context.insert(log)
        }
        if !open.isEmpty {
            try? context.save()
            logService.exportIfLinked(context: context)
        }
        let finished = tracker.finish(session.id)
        onFinish(finished)
        dismiss()
    }
}

// MARK: - Exercise card

/// One exercise: collapsed a summary, expanded the inputs. Saves on every ticked set.
struct ExerciseCard: View {
    let item: PlanItem
    let exercise: PlanExercise?
    let session: PlanSession
    let day: Date
    let order: Int
    let existing: ExerciseLog?
    let last: TrainingLogRow?
    /// Earlier entries of the same exercise and role, for the performance comparison.
    let previous: [TrainingLogRow]
    let readiness: PlanReadiness?
    let isExpanded: Bool
    let toggle: () -> Void
    /// Number of done sets and whether all planned sets are done.
    let setDone: (Int, Bool) -> Void

    @Environment(\.modelContext) private var context
    @State private var value: Double?
    @State private var weightText = ""
    @State private var sets: [SetDraft] = []
    @State private var rir: Int?
    @State private var note = ""
    @State private var skipped = false
    @State private var markedDone = false
    @FocusState private var noteFocused: Bool

    init(item: PlanItem, exercise: PlanExercise?, session: PlanSession, day: Date, order: Int, existing: ExerciseLog?,
         last: TrainingLogRow?, previous: [TrainingLogRow] = [], readiness: PlanReadiness?, isExpanded: Bool,
         toggle: @escaping () -> Void, setDone: @escaping (Int, Bool) -> Void) {
        self.item = item
        self.exercise = exercise
        self.session = session
        self.day = day
        self.order = order
        self.existing = existing
        self.last = last
        self.previous = previous
        self.readiness = readiness
        self.isExpanded = isExpanded
        self.toggle = toggle
        self.setDone = setDone

        // Starting values: the saved entry, completed with the plan and last time.
        let measure = exercise?.measureKind ?? .kg
        let prefill = ExerciseEntryLogic.prefill(item: item, measure: measure, last: last)
        let plannedSets = prefill.reps.map { SetDraft(reps: $0, done: false) }
        var value = prefill.value
        var sets = plannedSets
        var rir = prefill.rir
        var skipped = false
        var markedDone = false
        if let existing {
            skipped = existing.logStatus == .skipped
            value = existing.value ?? prefill.value
            if !skipped { rir = existing.rirLastSet }
            markedDone = !skipped && (measure == .check || measure == .contacts)
            let done = existing.reps.map { SetDraft(reps: $0, done: true) }
            sets = done + plannedSets.dropFirst(done.count)
            if sets.isEmpty { sets = plannedSets }
        }
        _value = State(initialValue: value)
        _weightText = State(initialValue: value.map(ExerciseEntryLogic.weight) ?? "")
        _sets = State(initialValue: sets)
        _rir = State(initialValue: rir)
        _note = State(initialValue: existing?.note ?? "")
        _skipped = State(initialValue: skipped)
        _markedDone = State(initialValue: markedDone)
    }

    struct SetDraft: Equatable {
        var reps: Int
        var done: Bool
    }

    private var measure: PlanMeasure { exercise?.measureKind ?? .kg }
    private var name: String { exercise?.name ?? item.exercise }
    private var hasSets: Bool { measure != .check && measure != .contacts }
    private var hasRIR: Bool { measure == .kg || measure == .reps || measure == .band }
    private var doneReps: [Int] { sets.filter(\.done).map(\.reps) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: toggle) { headerRow }
                .buttonStyle(.plain)

            if isExpanded {
                inputs
                    .transition(.opacity)
            }
        }
        .card()
        .overlay {
            if isExpanded {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(session.kind.tint.opacity(0.6), lineWidth: 1.5)
            }
        }
        .onChange(of: noteFocused) { _, focused in if !focused { persist() } }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            statusIcon
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private var statusIcon: some View {
        let symbol: String = if skipped {
            "xmark.circle.fill"
        } else if isComplete {
            "checkmark.circle.fill"
        } else if existing != nil {
            "circle.lefthalf.filled"
        } else {
            "circle"
        }
        Image(systemName: symbol)
            .font(.title2)
            .foregroundStyle(skipped ? Color.secondary : (existing != nil ? Color.green : Color.secondary.opacity(0.5)))
    }

    private var isComplete: Bool {
        switch measure {
        case .check, .contacts: markedDone
        default: !sets.isEmpty && sets.allSatisfy(\.done)
        }
    }

    private var title: String {
        return [name, PlanFormat.roleTitle(item.role)].compactMap { $0 }.joined(separator: " · ")
    }

    private var subtitle: String {
        if let existing, !isExpanded {
            let summary = ExerciseEntryLogic.summary(existing.row)
            guard !Calendar.current.isDate(existing.day, inSameDayAs: day) else { return summary }
            return existing.day.formatted(.dateTime.weekday(.abbreviated).locale(ExplorerFormat.locale)) + " · " + summary
        }
        return PlanFormat.detail(item, exercise: exercise)
    }

    // MARK: Inputs

    @ViewBuilder
    private var inputs: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let last {
                Text("Letztes Mal \(last.day.formatted(.dateTime.day().month(.twoDigits).locale(ExplorerFormat.locale))): \(ExerciseEntryLogic.summary(last))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let itemNote = item.note {
                Text(itemNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let requires = item.requires, !requires.isEmpty, let readiness,
               PlanEvaluation.state(of: requires, readiness: readiness) == .violated {
                HintRow(text: item.alternative ?? "Heute nicht wie geplant", systemImage: "exclamationmark.triangle.fill",
                        tint: .orange, small: true)
            }
        }

        if skipped {
            HStack {
                Text("Heute entfallen")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Doch machen") {
                    skipped = false
                    persist()
                }
            }
        } else {
            switch measure {
            case .kg: weightRow
            case .contacts:
                HStack {
                    Text("Kontakte").foregroundStyle(.secondary)
                    Spacer()
                    CountStepper(value: Binding(get: { Int(value ?? 0) }, set: { value = Double($0); if markedDone { persist() } }), step: 5)
                }
            default: EmptyView()
            }

            if hasSets {
                VStack(spacing: 6) {
                    HStack {
                        Text("Satz")
                            .frame(width: 30, alignment: .leading)
                        Text(setsColumnTitle)
                        Spacer()
                        Text("erledigt")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    ForEach(sets.indices, id: \.self) { index in
                        setRow(index)
                    }
                    HStack {
                        Button("Satz", systemImage: "plus") {
                            sets.append(SetDraft(reps: sets.last?.reps ?? 0, done: false))
                        }
                        Spacer()
                        Button("Satz", systemImage: "minus") { removeSet() }
                            .disabled(sets.count <= 1)
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }
            } else {
                Button {
                    markedDone.toggle()
                    persist()
                    if markedDone { setDone(1, true) }
                } label: {
                    Label(markedDone ? "Erledigt" : "Als erledigt markieren",
                          systemImage: markedDone ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(markedDone ? .green : session.kind.tint)
            }

            if hasRIR {
                VStack(alignment: .leading, spacing: 6) {
                    Text("RIR letzter Satz")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    RIRPicker(value: Binding(get: { rir }, set: { rir = $0; persist() }))
                }
            }

            if measure == .kg, !doneReps.isEmpty {
                let status = TrainingLog.status(value: value, reps: doneReps, rir: rir, item: item, measure: measure)
                VStack(alignment: .leading, spacing: 4) {
                    let e1rm = TrainingLog.e1rm(value: value, reps: doneReps, rir: rir, measure: measure.rawValue)
                    Text([status.title, e1rm.map { "e1RM \(ExerciseEntryLogic.weight($0)) kg" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let e1rm {
                        PerformanceLine(comparison: PerformanceForm.compare(today: e1rm, history: previous))
                    }
                    if isComplete, let advice = TrainingLog.advice(progression: item.progression, value: value, reps: doneReps,
                                                                    rir: rir, targetSets: item.sets) {
                        Label(ExerciseEntryLogic.adviceText(advice), systemImage: "arrow.up.forward.circle")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(session.kind.tint)
                    }
                }
            }
        }

        HStack {
            TextField("Notiz", text: $note, axis: .vertical)
                .focused($noteFocused)
                .font(.subheadline)
            if !skipped {
                Button("Entfällt") {
                    skipped = true
                    persist()
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var weightRow: some View {
        HStack(spacing: 12) {
            RoundButton(systemImage: "minus") { stepWeight(-ExerciseEntryLogic.weightStep) }
            TextField("kg", text: $weightText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.title2.weight(.semibold).monospacedDigit())
                .onChange(of: weightText) { _, text in
                    let parsed = ExerciseEntryLogic.parseWeight(text)
                    guard parsed != value else { return }
                    value = parsed
                    persist()
                }
            Text("kg")
                .foregroundStyle(.secondary)
            RoundButton(systemImage: "plus") { stepWeight(ExerciseEntryLogic.weightStep) }
        }
    }

    private func setRow(_ index: Int) -> some View {
        let draft = sets.indices.contains(index) ? sets[index] : SetDraft(reps: 0, done: false)
        let isNext = !draft.done && sets.firstIndex(where: { !$0.done }) == index
        let tint = session.kind.tint
        return HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(draft.done ? Color.green : (isNext ? tint : .secondary))
                .frame(width: 18)
            CountStepper(value: repBinding(index), step: measure == .s ? 5 : 1, unit: unitLabel)
            Spacer()
            Button {
                toggleSet(index)
            } label: {
                Image(systemName: draft.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 36))
                    .foregroundStyle(draft.done ? Color.green : tint)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(draft.done ? "Satz \(index + 1) erledigt" : "Satz \(index + 1) abhaken")
            .sensoryFeedback(.success, trigger: draft.done) { _, done in done }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(rowBackground(done: draft.done, isNext: isNext), in: .rect(cornerRadius: 14))
    }

    private func rowBackground(done: Bool, isNext: Bool) -> Color {
        if done { return Color.green.opacity(0.1) }
        if isNext { return session.kind.tint.opacity(0.1) }
        return Color.secondary.opacity(0.06)
    }

    /// "Wdh · Ziel 3–5", "Sekunden · Ziel 45".
    private var setsColumnTitle: String {
        let name = switch measure {
        case .s: "Sekunden"
        case .m: "Meter"
        default: exercise?.perSide == true ? "Wdh je Seite" : "Wdh"
        }
        let target: String? = switch measure {
        case .s, .m: item.target.map(PlanFormat.number) ?? item.reps.map(PlanFormat.range)
        default: item.reps.map(PlanFormat.range)
        }
        return target.map { "\(name) · Ziel \($0)" } ?? name
    }

    private var unitLabel: String? {
        switch measure {
        case .s: "s"
        case .m: "m"
        default: nil
        }
    }

    /// Bounds-checked, so removing a set cannot crash a row that is still on screen.
    private func repBinding(_ index: Int) -> Binding<Int> {
        Binding(
            get: { sets.indices.contains(index) ? sets[index].reps : 0 },
            set: {
                guard sets.indices.contains(index) else { return }
                sets[index].reps = $0
                if sets[index].done { persist() }
            }
        )
    }

    private func toggleSet(_ index: Int) {
        guard sets.indices.contains(index) else { return }
        sets[index].done.toggle()
        persist()
        if sets[index].done {
            let done = sets.filter(\.done).count
            setDone(done, sets.allSatisfy(\.done))
        }
    }

    private func removeSet() {
        guard sets.count > 1 else { return }
        if let index = sets.lastIndex(where: { !$0.done }) {
            sets.remove(at: index)
        } else {
            sets.removeLast()
            persist()
        }
    }

    private func stepWeight(_ delta: Double) {
        let new = max((value ?? 0) + delta, 0)
        value = new
        weightText = ExerciseEntryLogic.weight(new)
        persist()
    }

    // MARK: Save

    /// Writes the current state: done sets only. Without done sets (and not skipped or ticked) the entry is removed.
    private func persist() {
        let reps = hasSets ? doneReps : []
        let shouldExist = skipped || (!hasSets && markedDone) || !reps.isEmpty
        let log = currentLog()

        guard shouldExist else {
            if let log {
                context.delete(log)
                try? context.save()
                TrainingLogService.shared.exportIfLinked(context: context, allowedRemovals: 1)
            }
            return
        }

        let status: TrainingLogStatus = skipped
            ? .skipped
            : TrainingLog.status(value: value, reps: reps, rir: rir, item: item, measure: measure)
        let entry = log ?? {
            let new = ExerciseLog(day: day, planUnit: session.unit, sessionID: session.id, itemID: item.id, order: order,
                                  exerciseID: item.exercise, exerciseName: name, measure: measure.rawValue, status: status)
            context.insert(new)
            return new
        }()
        entry.planUnit = session.unit
        entry.applyPlan(item, exercise: exercise)
        entry.status = status.rawValue
        if skipped {
            entry.value = nil
            entry.reps = []
            entry.rirLastSet = nil
            entry.setsDone = 0
        } else {
            entry.value = (measure == .kg || measure == .contacts) ? value : nil
            entry.reps = reps
            entry.rirLastSet = hasRIR ? rir : nil
            entry.setsDone = switch measure {
            case .check: 1
            case .contacts: nil
            default: reps.count
            }
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.note = trimmed.isEmpty ? nil : trimmed
        entry.updatedAt = .now
        try? context.save()
        TrainingLogService.shared.exportIfLinked(context: context)
    }

    /// The stored entry, fetched fresh so two quick saves never create two entries.
    private func currentLog() -> ExerciseLog? {
        let sessionID = session.id
        let itemID = item.id
        let descriptor = FetchDescriptor<ExerciseLog>(predicate: #Predicate { $0.sessionID == sessionID && $0.itemID == itemID })
        let found = (try? context.fetch(descriptor)) ?? []
        if let existing, found.contains(where: { $0.id == existing.id }) { return found.first { $0.id == existing.id } }
        return found.first { $0.day == day } ?? found.max { $0.day < $1.day }
    }
}

extension ExerciseLog {
    /// Copies name, role and targets from the plan, so the log stays readable without the plan file.
    func applyPlan(_ item: PlanItem, exercise: PlanExercise?) {
        exerciseName = exercise?.name ?? item.exercise
        measure = (exercise?.measureKind ?? .kg).rawValue
        role = item.role
        category = exercise?.category
        targetSets = item.sets
        targetReps = TrainingLog.range(item.reps)
        targetRIR = TrainingLog.range(item.rir)
        targetValue = item.target
    }
}

/// Top of the training screen: training time (running, paused or not started) and the progress ring.
struct WorkoutHero: View {
    let session: PlanSession
    let progress: SessionProgress
    let workout: ActiveWorkout?
    let start: () -> Void
    var pause: () -> Void = {}

    var body: some View {
        let tint = session.kind.tint
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    UnitBadge(unit: session.unit)
                    if let minutes = session.durationMin {
                        Text("ca. \(minutes) min")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let workout, let timerStart = workout.timerStart {
                    Text(timerStart, style: .timer)
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        .accessibilityLabel("Trainingszeit")
                    Button(action: pause) {
                        Label("Pausieren", systemImage: "pause.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(tint)
                } else if let workout {
                    Text(WorkoutFormat.duration(workout.elapsed()))
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button(action: start) {
                        Label("Fortsetzen", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                } else {
                    Button(action: start) {
                        Label("Training starten", systemImage: "play.fill")
                            .font(.headline)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    Text("Startet auch mit dem ersten abgehakten Satz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            ProgressRing(value: Double(progress.entered), total: Double(max(progress.total, 1)), tint: tint) {
                VStack(spacing: 0) {
                    Text("\(progress.entered)/\(progress.total)")
                        .font(.headline.monospacedDigit())
                    Text("Übungen")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 84, height: 84)
        }
        .card()
    }
}

nonisolated enum WorkoutFormat {
    /// "24:13", "1:02:03".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds), 0)
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// "52 min", "1 h 5 min".
    static func minutes(_ seconds: TimeInterval) -> String {
        let total = Int((seconds / 60).rounded())
        return total >= 60 ? "\(total / 60) h \(total % 60) min" : "\(total) min"
    }
}

// MARK: - Performance

/// Today's e1RM against the last sessions of the same exercise: "+3 % zum Schnitt", "Neuer Bestwert".
struct PerformanceLine: View {
    let comparison: PerformanceForm.Comparison

    var body: some View {
        HStack(spacing: 8) {
            if let change = comparison.vsRecent {
                Label("\(PerformanceForm.percent(change)) zum Schnitt der letzten \(PerformanceForm.recentCount)",
                      systemImage: change >= 0.01 ? "arrow.up.right" : (change <= -0.05 ? "arrow.down.right" : "arrow.right"))
                    .foregroundStyle(change >= 0.01 ? Color.green : (change <= -0.05 ? Color.orange : Color.secondary))
            }
            if comparison.isBest {
                Label("Neuer Bestwert", systemImage: "trophy.fill")
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.yellow.opacity(0.15), in: .capsule)
            }
        }
        .font(.footnote.weight(.semibold))
    }
}

// MARK: - Progress ring

struct ProgressRing<Label: View>: View {
    let value: Double
    let total: Double
    let tint: Color
    @ViewBuilder var label: Label

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.15), lineWidth: 9)
            Circle()
                .trim(from: 0, to: min(value / total, 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.snappy, value: value)
            label
        }
    }
}

// MARK: - Rest bar

/// Countdown at the bottom of the training screen.
struct RestBar: View {
    let end: Date
    let total: Int
    let tint: Color
    let extend: (Int) -> Void
    let skip: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pause")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                    .font(.title.weight(.bold).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .frame(minWidth: 76, alignment: .leading)
                ProgressView(timerInterval: end.addingTimeInterval(-Double(total))...end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(tint)
            }
            Group {
                Button("−15") { extend(-15) }
                Button("+30") { extend(30) }
            }
            .buttonStyle(.bordered)
            .tint(tint)
            Button("Weiter", action: skip)
                .buttonStyle(.borderedProminent)
                .tint(tint)
        }
        .font(.subheadline.weight(.semibold))
        .padding()
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Controls

/// − value + with large touch targets.
struct CountStepper: View {
    @Binding var value: Int
    var step = 1
    var unit: String?

    var body: some View {
        HStack(spacing: 14) {
            RoundButton(systemImage: "minus") { value = max(value - step, 0) }
            Text(unit.map { "\(value) \($0)" } ?? "\(value)")
                .font(.title3.weight(.semibold).monospacedDigit())
                .frame(minWidth: 44)
                .contentTransition(.numericText())
            RoundButton(systemImage: "plus") { value += step }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

struct RoundButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(.tint.opacity(0.14), in: .circle)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(systemImage == "plus" ? "mehr" : "weniger")
    }
}

/// RIR 0–5 as equal-width chips; tapping the selected one clears it.
struct RIRPicker: View {
    @Binding var value: Int?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0...5, id: \.self) { rir in
                let selected = value == rir
                Button {
                    value = selected ? nil : rir
                } label: {
                    Text(rir == 5 ? "5+" : "\(rir)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.12)),
                                    in: .rect(cornerRadius: 9))
                }
                .buttonStyle(.borderless)
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}
