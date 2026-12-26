import SwiftData
import SwiftUI

/// Full-screen training mode for one planned session: exercises as cards, sets ticked off one by one,
/// rest timer after each set, training time on top. Ticking a set is the main action; once everything is
/// entered, the bottom bar offers to finish. Entries are saved as soon as a set is ticked.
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
    @State private var saveError: String?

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
                VStack(alignment: .leading, spacing: Theme.m) {
                    header(entries: entries)

                    ForEach(session.items) { item in
                        let exercise = plan.exercise(item.exercise)
                        if item.isDropped {
                            PlanItemRow(item: item, exercise: exercise, readiness: nil)
                                .padding(.horizontal, Theme.l)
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
                        HintRow(text: error, tone: .caution)
                    } else if !logService.isLinked {
                        Text("Trainingslog nicht verknüpft: Einstellungen → Dateien für die Planung.")
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, Theme.l)
                .padding(.bottom, Theme.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.screenBackground)
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(entries: entries) }
            .navigationTitle(session.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Verkleinern", systemImage: "chevron.down") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Beenden") { confirmFinish = true }
                        .confirmationDialog(finishTitle(entries: entries), isPresented: $confirmFinish, titleVisibility: .visible) {
                            let open = openItems(entries: entries)
                            if open.isEmpty {
                                Button("Beenden") { finish(skipping: []) }
                            } else {
                                Button("Offene als entfallen markieren") { finish(skipping: open) }
                                Button("Offen lassen, später weiter") { finish(skipping: []) }
                            }
                        }
                }
                // The decimal pad has no return key.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .saveFailureAlert($saveError)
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

    /// Rest countdown while resting, "Training beenden" once every set is entered.
    @ViewBuilder
    private func bottomBar(entries: [String: ExerciseLog]) -> some View {
        if let active = current, active.isRunning, let end = active.restEndsAt {
            RestBar(end: end, total: active.restSeconds ?? WorkoutTracker.defaultRest,
                    extend: { tracker.extendRest(session.id, by: $0) }, skip: { tracker.skipRest(session.id) })
        } else if isAllDone(entries: entries) {
            // Nothing is open, so no confirmation is needed.
            ActionBar {
                Button("Training beenden") { finish(skipping: []) }
                    .buttonStyle(.primaryAction)
            }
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

    /// Every exercise is skipped or has all its planned sets.
    private func isAllDone(entries: [String: ExerciseLog]) -> Bool {
        !loggable.isEmpty && loggable.allSatisfy { item in
            guard let log = entries[item.id] else { return false }
            return log.logStatus == .skipped || log.reps.isEmpty || log.reps.count >= (item.sets ?? 1)
        }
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
            // Keep the screen open, so nothing is lost and finishing can be tried again.
            if let message = context.saveMessage(undoOnFailure: true) {
                saveError = message
                return
            }
            logService.exportIfLinked(context: context)
        }
        Haptics.success()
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
    @State private var saveError: String?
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
        VStack(alignment: .leading, spacing: Theme.m) {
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
                    .strokeBorder(Theme.primary, lineWidth: 1.5)
            }
        }
        .saveFailureAlert($saveError)
        .onChange(of: noteFocused) { _, focused in if !focused { persist() } }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: Theme.m) {
            statusIcon
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text(title)
                    .font(.cardTitle)
                    .foregroundStyle(Theme.text)
                Text(subtitle.capitalizedFirst.unitsKeptTogether)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.down")
                .font(.detail.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .frame(minHeight: Theme.touch)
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
            .font(.metric)
            .foregroundStyle(skipped || existing == nil ? Theme.series2 : StatusTone.good.mark)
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
        VStack(alignment: .leading, spacing: Theme.xs) {
            if let last {
                Text("Letztes Mal \(last.day.formatted(.dateTime.day().month(.twoDigits).locale(ExplorerFormat.locale))): \(ExerciseEntryLogic.summary(last))")
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let itemNote = item.note {
                Text(itemNote)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let requires = item.requires, !requires.isEmpty, let readiness,
               PlanEvaluation.state(of: requires, readiness: readiness) == .violated {
                HintRow(text: item.alternative ?? "Heute nicht wie geplant", tone: .caution)
            }
        }

        if skipped {
            HStack {
                Text("Heute entfallen")
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button("Doch machen") {
                    skipped = false
                    persist()
                }
                .buttonStyle(.secondaryAction)
            }
        } else {
            switch measure {
            case .kg: weightRow
            case .contacts:
                HStack {
                    Text("Kontakte").foregroundStyle(Theme.textSecondary)
                    Spacer()
                    CountStepper(value: Binding(get: { Int(value ?? 0) }, set: { value = Double($0); if markedDone { persist() } }), step: 5)
                }
            default: EmptyView()
            }

            if hasSets {
                VStack(spacing: Theme.s) {
                    HStack {
                        Text(setsColumnTitle)
                        Spacer()
                        Text("Erledigt")
                    }
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                    ForEach(sets.indices, id: \.self) { index in
                        setRow(index)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            addSetButton
                            Spacer(minLength: Theme.s)
                            removeSetButton
                        }
                        VStack(alignment: .leading, spacing: Theme.s) {
                            addSetButton
                            removeSetButton
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.secondaryAction)
                }
            } else {
                let toggleDone = {
                    markedDone.toggle()
                    persist()
                    if markedDone { setDone(1, true) }
                }
                if markedDone {
                    Button("Erledigt", systemImage: "checkmark.circle.fill", action: toggleDone)
                        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                } else {
                    Button("Als erledigt abhaken", action: toggleDone)
                        .buttonStyle(.primaryAction)
                }
            }

            if hasRIR {
                VStack(alignment: .leading, spacing: Theme.s) {
                    Text("RIR letzter Satz")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                    RIRPicker(value: Binding(get: { rir }, set: { rir = $0; persist() }))
                }
            }

            if measure == .kg, !doneReps.isEmpty {
                let status = TrainingLog.status(value: value, reps: doneReps, rir: rir, item: item, measure: measure)
                VStack(alignment: .leading, spacing: Theme.xs) {
                    let e1rm = TrainingLog.e1rm(value: value, reps: doneReps, rir: rir, measure: measure.rawValue)
                    Text([status.title, e1rm.map { "e1RM \(ExerciseEntryLogic.weight($0)) kg" }].compactMap { $0 }.joined(separator: " · ").capitalizedFirst)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                    if let e1rm {
                        PerformanceLine(comparison: PerformanceForm.compare(today: e1rm, history: previous))
                    }
                    if isComplete, let advice = TrainingLog.advice(progression: item.progression, value: value, reps: doneReps,
                                                                    rir: rir, targetSets: item.sets) {
                        Label(ExerciseEntryLogic.adviceText(advice), systemImage: "arrow.up.forward.circle")
                            .font(.detail.weight(.medium))
                            .foregroundStyle(Theme.primary)
                    }
                }
            }
        }

        HStack {
            TextField("Notiz", text: $note, axis: .vertical)
                .focused($noteFocused)
                .font(.bodyText)
            if !skipped {
                Button("Entfällt") {
                    skipped = true
                    persist()
                }
                .buttonStyle(.secondaryAction)
            }
        }
    }

    private var addSetButton: some View {
        Button("Satz dazu", systemImage: "plus") {
            sets.append(SetDraft(reps: sets.last?.reps ?? 0, done: false))
        }
    }

    private var removeSetButton: some View {
        Button("Satz weg", systemImage: "minus") { removeSet() }
            .disabled(sets.count <= 1)
            .opacity(sets.count <= 1 ? 0.4 : 1)
    }

    private var weightRow: some View {
        HStack(spacing: Theme.m) {
            RoundButton(systemImage: "minus") { stepWeight(-ExerciseEntryLogic.weightStep) }
            TextField("kg", text: $weightText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.metric)
                .onChange(of: weightText) { _, text in
                    let parsed = ExerciseEntryLogic.parseWeight(text)
                    guard parsed != value else { return }
                    value = parsed
                    persist()
                }
            Text("kg")
                .foregroundStyle(Theme.textSecondary)
            RoundButton(systemImage: "plus") { stepWeight(ExerciseEntryLogic.weightStep) }
        }
    }

    private func setRow(_ index: Int) -> some View {
        let draft = sets.indices.contains(index) ? sets[index] : SetDraft(reps: 0, done: false)
        let isNext = !draft.done && sets.firstIndex(where: { !$0.done }) == index
        return HStack(spacing: Theme.s) {
            Text("\(index + 1)")
                .font(.cardTitle)
                .foregroundStyle(isNext ? Theme.primary : Theme.textSecondary)
                .frame(minWidth: 16)
                .accessibilityLabel("Satz \(index + 1)")
            CountStepper(value: repBinding(index), step: measure == .s ? 5 : 1, unit: unitLabel)
            Spacer(minLength: 0)
            Button {
                toggleSet(index)
            } label: {
                Image(systemName: draft.done ? "checkmark.circle.fill" : "circle")
                    .font(.metric)
                    .foregroundStyle(draft.done ? StatusTone.good.mark : Theme.primary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 56, height: Theme.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(draft.done ? "Satz \(index + 1) erledigt" : "Satz \(index + 1) abhaken")
            .sensoryFeedback(.success, trigger: draft.done) { _, done in done }
        }
        .padding(.leading, Theme.s)
        .padding(.vertical, Theme.xs)
        .background(isNext ? Theme.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: Theme.controlRadius))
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
                saveError = context.saveMessage()
                if saveError == nil { TrainingLogService.shared.exportIfLinked(context: context, allowedRemovals: 1) }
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
        saveError = context.saveMessage()
        if saveError == nil { TrainingLogService.shared.exportIfLinked(context: context) }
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

/// Top of the training screen: training time (running, paused or not started) and one segment per exercise.
struct WorkoutHero: View {
    let session: PlanSession
    let progress: SessionProgress
    let workout: ActiveWorkout?
    let start: () -> Void
    var pause: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.s) {
                    time.fixedSize()
                    Spacer(minLength: Theme.s)
                    timerButton
                }
                VStack(alignment: .leading, spacing: Theme.s) {
                    time
                    timerButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.secondaryAction)
            SegmentBar(filled: progress.entered, total: progress.total)
            Text("\(progress.entered) von \(progress.total) Übungen")
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let timerStart = workout?.timerStart {
                Text(timerStart, style: .timer)
                    .font(.metric)
                    .foregroundStyle(Theme.text)
                    .accessibilityLabel("Trainingszeit")
            } else {
                Text(WorkoutFormat.duration(workout?.elapsed() ?? 0))
                    .font(.metric)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(caption)
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder
    private var timerButton: some View {
        if workout?.isRunning == true {
            Button("Pausieren", systemImage: "pause.fill", action: pause)
        } else {
            Button(workout == nil ? "Starten" : "Fortsetzen", systemImage: "play.fill", action: start)
        }
    }

    private var caption: String {
        if let workout { return workout.isRunning ? "Trainingszeit" : "Pausiert" }
        return "Startet mit dem ersten Satz"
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
        VStack(alignment: .leading, spacing: Theme.xs) {
            if let change = comparison.vsRecent {
                let tone: StatusTone = change >= 0.01 ? .good : (change <= -0.05 ? .caution : .neutral)
                Label("\(PerformanceForm.percent(change)) zum Schnitt der letzten \(PerformanceForm.recentCount)",
                      systemImage: change >= 0.01 ? "arrow.up.right" : (change <= -0.05 ? "arrow.down.right" : "arrow.right"))
                    .foregroundStyle(tone.text)
            }
            if comparison.isBest {
                Label("Neuer Bestwert", systemImage: "trophy")
                    .foregroundStyle(StatusTone.good.text)
            }
        }
        .font(.detail.weight(.semibold))
    }
}

// MARK: - Rest bar

/// Countdown at the bottom of the training screen.
struct RestBar: View {
    let end: Date
    let total: Int
    let extend: (Int) -> Void
    let skip: () -> Void

    var body: some View {
        ActionBar {
            VStack(spacing: Theme.s) {
                // Large text: the buttons move below the time instead of being cut off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.s) {
                        time
                        Spacer(minLength: Theme.s)
                        buttons
                    }
                    VStack(alignment: .leading, spacing: Theme.s) {
                        time
                        HStack(spacing: Theme.s) { buttons }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.secondaryAction)
                ProgressView(timerInterval: end.addingTimeInterval(-Double(total))...end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(Theme.primary)
            }
        }
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pause")
                .font(.detail)
                .foregroundStyle(Theme.textSecondary)
            // Timer text asks for all the width it can get; a hidden "00:00" sets its size.
            Text("00:00")
                .font(.metric)
                .hidden()
                .overlay(alignment: .leading) {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                        .font(.metric)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button("−15") { extend(-15) }
            .accessibilityLabel("15 Sekunden kürzer")
        Button("+30") { extend(30) }
            .accessibilityLabel("30 Sekunden länger")
        Button("Weiter", action: skip)
    }
}

// MARK: - Controls

/// − value + with large touch targets.
struct CountStepper: View {
    @Binding var value: Int
    var step = 1
    var unit: String?

    var body: some View {
        HStack(spacing: Theme.xs) {
            RoundButton(systemImage: "minus") { value = max(value - step, 0) }
            Text(unit.map { "\(value) \($0)" } ?? "\(value)")
                .font(.cardTitle)
                .frame(minWidth: 44)
                .contentTransition(.numericText())
            RoundButton(systemImage: "plus") { value += step }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

/// RIR 0–5 as equal-width chips; tapping the selected one clears it.
struct RIRPicker: View {
    @Binding var value: Int?

    var body: some View {
        HStack(spacing: Theme.s) {
            ForEach(0...5, id: \.self) { rir in
                let selected = value == rir
                Button {
                    value = selected ? nil : rir
                } label: {
                    Text(rir == 5 ? "5+" : "\(rir)")
                        .font(.bodyText.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: Theme.touch)
                        .foregroundStyle(selected ? Color.white : Theme.text)
                        .background(selected ? Theme.primaryFill : Theme.control, in: .rect(cornerRadius: Theme.badgeRadius))
                }
                .buttonStyle(.borderless)
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}
