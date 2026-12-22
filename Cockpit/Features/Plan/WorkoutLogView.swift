import SwiftData
import SwiftUI

/// "Training eintragen": the exercises of one planned session; each opens the editor.
struct WorkoutLogView: View {
    let session: PlanSession
    let plan: PlanDocument
    let day: Date
    /// Morning values of the day, for the `requires` hints; `nil` lists conditions without judging them.
    let readiness: PlanReadiness?

    @Environment(\.dismiss) private var dismiss
    @Query private var logs: [ExerciseLog]
    @State private var logService = TrainingLogService.shared

    var body: some View {
        let dayLogs = Dictionary(logs.filter { $0.day == day }.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        let history = logs.map(\.row)
        let loggable = session.items.filter { !$0.isDropped }
        let doneCount = loggable.filter { dayLogs[$0.id] != nil }.count

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        UnitBadge(unit: session.unit, large: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.title)
                                .font(.headline)
                            Text("\(doneCount) von \(loggable.count) eingetragen")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let note = session.note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Übungen") {
                    ForEach(session.items) { item in
                        let exercise = plan.exercise(item.exercise)
                        let log = dayLogs[item.id]
                        if item.isDropped {
                            PlanItemRow(item: item, exercise: exercise, readiness: nil)
                        } else {
                            NavigationLink {
                                ExerciseLogEditor(
                                    item: item,
                                    exercise: exercise,
                                    session: session,
                                    day: day,
                                    order: session.items.firstIndex(of: item) ?? 0,
                                    existing: log,
                                    last: ExerciseEntryLogic.last(exerciseID: item.exercise, role: item.role, before: day, in: history)
                                )
                            } label: {
                                PlanItemRow(item: item, exercise: exercise, readiness: readiness, logged: log?.row)
                            }
                        }
                    }
                }

                Section {
                    if !logService.isLinked {
                        Label("Log-Datei noch nicht verknüpft: Daten → Export.", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if let error = logService.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    Text("Belastung (RPE) und Schmerzen nach dem Training wie gewohnt an der Einheit eintragen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Training eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}

/// One exercise: load, reps per set, RIR of the last set, note. Prefilled from the plan and last time.
struct ExerciseLogEditor: View {
    let item: PlanItem
    let exercise: PlanExercise?
    let session: PlanSession
    let day: Date
    let order: Int
    let existing: ExerciseLog?
    let last: TrainingLogRow?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ExerciseEntry(value: nil, reps: [], rir: nil)
    @State private var weightText = ""
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false

    private var measure: PlanMeasure { exercise?.measureKind ?? .kg }
    private var name: String { exercise?.name ?? item.exercise }
    private var hasSets: Bool { measure != .check && measure != .contacts }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    let detail = PlanFormat.detail(item, exercise: exercise)
                    if !detail.isEmpty {
                        Text("Plan: \(detail)")
                            .font(.subheadline)
                            .monospacedDigit()
                    }
                    if let last {
                        Text("Letztes Mal (\(last.day.formatted(.dateTime.day().month(.twoDigits).locale(ExplorerFormat.locale)))): \(ExerciseEntryLogic.summary(last))")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    if let itemNote = item.note {
                        Text(itemNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            switch measure {
            case .kg:
                Section("Gewicht") { weightRow }
            case .contacts:
                Section("Kontakte") {
                    CountStepper(value: Binding(get: { Int(entry.value ?? 0) }, set: { entry.value = Double($0) }), step: 5, unit: "Kontakte")
                }
            case .check:
                Section {
                    Label("Wird als erledigt gespeichert.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            case .reps, .band, .s, .m:
                EmptyView()
            }

            if hasSets {
                Section(setsTitle) {
                    ForEach(entry.reps.indices, id: \.self) { index in
                        HStack {
                            Text("Satz \(index + 1)")
                                .foregroundStyle(.secondary)
                            Spacer()
                            CountStepper(value: repBinding(index), step: measure == .s ? 5 : 1, unit: unitLabel)
                        }
                    }
                    HStack {
                        Button("Satz dazu", systemImage: "plus") {
                            entry.reps.append(entry.reps.last ?? 0)
                        }
                        Spacer()
                        Button("Satz weg", systemImage: "minus", role: .destructive) {
                            entry.reps.removeLast()
                        }
                        .disabled(entry.reps.count <= 1)
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }
            }

            if measure == .kg || measure == .reps || measure == .band {
                Section("RIR letzter Satz") {
                    RIRPicker(value: $entry.rir)
                }
            }

            Section("Notiz") {
                TextField("optional", text: $note, axis: .vertical)
            }

            Section {
                let status = TrainingLog.status(value: entry.value, reps: entry.reps, rir: entry.rir, item: item, measure: measure)
                LabeledContent("Status", value: status.title)
                if measure == .kg, let e1rm = TrainingLog.e1rm(value: entry.value, reps: entry.reps, rir: entry.rir, measure: measure.rawValue) {
                    LabeledContent("e1RM (Schätzung)", value: "\(ExerciseEntryLogic.weight(e1rm)) kg")
                }
                if measure == .kg, let advice = TrainingLog.advice(progression: item.progression, value: entry.value,
                                                                   reps: entry.reps, rir: entry.rir, targetSets: item.sets) {
                    Label(ExerciseEntryLogic.adviceText(advice), systemImage: "arrow.up.forward.circle")
                        .foregroundStyle(Color.accentColor)
                }
            }

            Section {
                Button("Heute entfallen", systemImage: "xmark.circle") { save(skipped: true) }
                if existing != nil {
                    Button("Eintrag löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Speichern") { save(skipped: false) }
                    .disabled(measure == .kg && entry.value == nil)
            }
        }
        .confirmationDialog("Eintrag löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { delete() }
        }
        .onAppear(perform: load)
    }

    /// Bounds-checked, so removing the last set cannot crash a row that is still on screen.
    private func repBinding(_ index: Int) -> Binding<Int> {
        Binding(
            get: { entry.reps.indices.contains(index) ? entry.reps[index] : 0 },
            set: { if entry.reps.indices.contains(index) { entry.reps[index] = $0 } }
        )
    }

    private var setsTitle: String {
        switch measure {
        case .s: "Sekunden je Satz"
        case .m: "Meter je Satz"
        default: exercise?.perSide == true ? "Wiederholungen je Satz (je Seite)" : "Wiederholungen je Satz"
        }
    }

    private var unitLabel: String? {
        switch measure {
        case .s: "s"
        case .m: "m"
        default: nil
        }
    }

    private var weightRow: some View {
        HStack(spacing: 12) {
            RoundButton(systemImage: "minus") { stepWeight(-ExerciseEntryLogic.weightStep) }
            TextField("kg", text: $weightText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.title2.weight(.semibold).monospacedDigit())
                .onChange(of: weightText) { _, text in entry.value = ExerciseEntryLogic.parseWeight(text) }
            Text("kg")
                .foregroundStyle(.secondary)
            RoundButton(systemImage: "plus") { stepWeight(ExerciseEntryLogic.weightStep) }
        }
    }

    private func stepWeight(_ delta: Double) {
        let value = max((entry.value ?? 0) + delta, 0)
        entry.value = value
        weightText = ExerciseEntryLogic.weight(value)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let existing, existing.logStatus != .skipped {
            entry = ExerciseEntry(value: existing.value, reps: existing.reps, rir: existing.rirLastSet)
            if hasSets && entry.reps.isEmpty { entry.reps = ExerciseEntryLogic.prefill(item: item, measure: measure, last: last).reps }
        } else {
            entry = ExerciseEntryLogic.prefill(item: item, measure: measure, last: last)
        }
        note = existing?.note ?? ""
        weightText = entry.value.map(ExerciseEntryLogic.weight) ?? ""
    }

    private func save(skipped: Bool) {
        let status: TrainingLogStatus = skipped
            ? .skipped
            : TrainingLog.status(value: entry.value, reps: entry.reps, rir: entry.rir, item: item, measure: measure)
        let log = existing ?? ExerciseLog(day: day, planUnit: session.unit, sessionID: session.id, itemID: item.id,
                                          order: order, exerciseID: item.exercise, exerciseName: name,
                                          measure: measure.rawValue, status: status)
        log.planUnit = session.unit
        log.sessionID = session.id
        log.exerciseName = name
        log.measure = measure.rawValue
        log.role = item.role
        log.category = exercise?.category
        log.targetSets = item.sets
        log.targetReps = TrainingLog.range(item.reps)
        log.targetRIR = TrainingLog.range(item.rir)
        log.targetValue = item.target
        log.status = status.rawValue
        if skipped {
            log.value = nil
            log.reps = []
            log.rirLastSet = nil
            log.setsDone = 0
        } else {
            log.value = (measure == .kg || measure == .contacts) ? entry.value : nil
            log.reps = hasSets ? entry.reps : []
            log.rirLastSet = (measure == .kg || measure == .reps || measure == .band) ? entry.rir : nil
            log.setsDone = switch measure {
            case .check: 1
            case .contacts: nil
            default: entry.reps.count
            }
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        log.note = trimmed.isEmpty ? nil : trimmed
        log.updatedAt = .now
        if existing == nil { context.insert(log) }
        try? context.save()
        TrainingLogService.shared.exportIfLinked(context: context)
        dismiss()
    }

    private func delete() {
        guard let existing else { return }
        context.delete(existing)
        try? context.save()
        TrainingLogService.shared.exportIfLinked(context: context, allowedRemovals: 1)
        dismiss()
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
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.14), in: .circle)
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
                        .background(selected ? Color.accentColor : Color.secondary.opacity(0.12), in: .rect(cornerRadius: 9))
                }
                .buttonStyle(.borderless)
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}
