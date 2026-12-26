import SwiftData
import SwiftUI

/// What the session sheet edits: a workout from Apple Health, an existing log, or a session without the watch.
struct SessionDraft: Identifiable {
    let id = UUID()
    let day: Date
    var suggested: SuggestedSession?
    var existing: CompletedSession?
    /// Times from the training mode, when no watch workout covers it.
    var manual: ManualSession?
}

struct ManualSession {
    let start: Date
    let durationMin: Int
    let planUnit: String
}

struct SessionLogView: View {
    let draft: SessionDraft

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kind: SessionKind = .gym
    /// How the unit was found; `nil` once it was changed by hand or for saved entries.
    @State private var match: SessionMatch.Result?
    @State private var planUnit: String?
    @State private var start = Date.now
    @State private var durationMin = 60
    @State private var rpe: Int?
    @State private var matchIndex: Int?
    @State private var throwVolume: Int?
    @State private var kneeLeft: Int?
    @State private var kneeRight: Int?
    @State private var shoulderLeft: Int?
    @State private var shoulderRight: Int?
    @State private var elbow: Int?
    @State private var shoulderTriggers: Set<Int> = []
    @State private var minutesPlayed: Int?
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmHide = false
    @State private var confirmDelete = false
    @State private var initialState: [String] = []
    @State private var saveError: String?
    /// The new entry after a failed attempt, so trying again does not create a second one.
    @State private var created: CompletedSession?

    /// Everything that can be entered, to notice unsaved changes.
    private var formState: [String] {
        [kind.rawValue, planUnit ?? "", "\(start.timeIntervalSince1970)", "\(durationMin)", note, "\(shoulderTriggers.sorted())"]
            + [rpe, matchIndex, throwVolume, kneeLeft, kneeRight, shoulderLeft, shoulderRight, elbow, minutesPlayed].map { $0.map(String.init) ?? "" }
    }

    private var fromHealth: Bool { draft.suggested != nil || draft.existing?.workoutIDs.isEmpty == false }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    unitRow
                    if !fromHealth {
                        DatePicker("Beginn", selection: $start, displayedComponents: .hourAndMinute)
                    }
                    Stepper("Dauer: \(durationMin) min", value: $durationMin, in: 5...300, step: 5)
                }

                Section {
                    VStack(alignment: .leading, spacing: Theme.s) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Session-RPE")
                                .font(.bodyText.weight(.medium))
                            Spacer()
                            Text(rpe.map { "\($0) · \(SessionScales.rpeLabel($0))" } ?? "Offen")
                                .font(.bodyText.weight(rpe == nil ? .regular : .semibold))
                                .foregroundStyle(rpe == nil ? Theme.textSecondary : Theme.primary)
                        }
                        ScaleSlider(range: 0...10, value: $rpe, low: "Ruhe", high: "maximal")
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Wie anstrengend war es?")
                        .textCase(nil)
                } footer: {
                    SectionNote("Am besten 30 Minuten nach dem Training. Last = RPE × Dauer\(rpe.map { ": \($0 * durationMin)" } ?? "").")
                }

                Section {
                    painRow("Knie links", value: $kneeLeft)
                    painRow("Knie rechts", value: $kneeRight)
                    painRow("Schulter links", value: $shoulderLeft)
                    painRow("Schulter rechts", value: $shoulderRight)
                    painRow("Ellenbogen", value: $elbow)
                    if (shoulderLeft ?? 0) > 0 || (shoulderRight ?? 0) > 0 {
                        VStack(alignment: .leading, spacing: Theme.s) {
                            Text("Schulter: Auslöser")
                                .font(.bodyText.weight(.medium))
                            MultiChoiceButtons(options: SessionScales.shoulderTriggers, selection: $shoulderTriggers)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    HStack {
                        Text("Beschwerden dabei")
                        Spacer()
                        Button("Keine Beschwerden") {
                            kneeLeft = 0
                            kneeRight = 0
                            shoulderLeft = 0
                            shoulderRight = 0
                            elbow = 0
                        }
                        .font(.bodyText.weight(.semibold))
                        .frame(minHeight: Theme.touch)
                        .textCase(nil)
                    }
                }

                if kind == .handball {
                    Section("Handball") {
                        if matchIndex == 1 {
                            Stepper(value: Binding(get: { minutesPlayed ?? 0 }, set: { minutesPlayed = $0 }), in: 0...120, step: 5) {
                                LabeledContent("Spielminuten", value: minutesPlayed.map { "\($0) min" } ?? "Offen")
                            }
                            if minutesPlayed == nil {
                                HintRow(text: "Spielminuten fehlen noch.", tone: .caution)
                            }
                        }
                        VStack(alignment: .leading, spacing: Theme.s) {
                            Text("Wurfvolumen")
                                .font(.bodyText.weight(.medium))
                            OptionButtons(options: SessionScales.throwVolumes, selection: $throwVolume)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Notiz") {
                    TextField("optional", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }

                if draft.existing != nil || draft.suggested != nil {
                    Section {
                        if draft.existing != nil {
                            Button(fromHealth ? "RPE-Eintrag löschen" : "Einheit löschen", role: .destructive) { confirmDelete = true }
                        }
                        if draft.suggested != nil {
                            Button("Workout ausblenden (falsch erkannt)", role: .destructive) { confirmHide = true }
                        }
                    } footer: {
                        Text(fromHealth ? "Das Workout in Apple Health bleibt erhalten. Wieder einblenden: Einstellungen → Gespeicherte Tage." : "")
                    }
                }
            }
            .listDesign()
            .alert("Workout ausblenden?", isPresented: $confirmHide) {
                Button("Abbrechen", role: .cancel) {}
                Button("Ausblenden", role: .destructive, action: hideWorkout)
            } message: {
                Text("Es zählt dann nirgends mehr mit. Ein RPE-Eintrag dazu wird gelöscht.")
            }
            .navigationTitle(draft.existing == nil ? "Einheit erfassen" : "Einheit bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Eintrag löschen?", isPresented: $confirmDelete) {
                Button("Abbrechen", role: .cancel) {}
                Button("Löschen", role: .destructive, action: deleteEntry)
            } message: {
                Text("RPE, Notiz und weitere Angaben zu dieser Einheit werden gelöscht.")
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ActionBar {
                    Button("Speichern", action: save)
                        .buttonStyle(.primaryAction)
                }
            }
            .formDismissGuard(hasChanges: loaded && formState != initialState, discard: discard)
            .saveFailureAlert($saveError)
            .onAppear {
                guard !loaded else { return }
                load()
                initialState = formState
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let existing = draft.existing {
            kind = existing.sessionKind
            planUnit = existing.effectivePlanUnit
            start = existing.start
            durationMin = existing.durationMin
            rpe = existing.sessionRPE
            matchIndex = existing.isMatch.map { $0 ? 1 : 0 }
            throwVolume = existing.throwVolume
            kneeLeft = existing.kneePainLeft
            kneeRight = existing.kneePainRight
            shoulderLeft = existing.shoulderPainLeft
            shoulderRight = existing.shoulderPainRight
            elbow = existing.elbowPain
            shoulderTriggers = Set(existing.shoulderTriggers.compactMap { SessionScales.shoulderTriggers.firstIndex(of: $0) })
            minutesPlayed = existing.minutesPlayed
            note = existing.note ?? ""
        } else if let suggested = draft.suggested {
            kind = suggested.kind
            assignUnit(kind: suggested.kind, start: suggested.start, end: suggested.end)
            start = suggested.start
            durationMin = max(5, Int(suggested.activeMinutes.rounded()))
        } else if let manual = draft.manual {
            selectPlanUnit(manual.planUnit)
            start = manual.start
            durationMin = manual.durationMin
        } else if Calendar.current.isDate(draft.day, inSameDayAs: .now) {
            let now = Date.now
            let rounded = Calendar.current.date(bySetting: .second, value: 0, of: now) ?? now
            start = rounded.addingTimeInterval(-3600)
            assignUnit(kind: nil, start: start, end: now)
        } else {
            // A past day: default to the evening of that day.
            start = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: draft.day) ?? draft.day
            assignUnit(kind: nil, start: start, end: start.addingTimeInterval(3600))
        }
    }

    /// Finds the unit from the exercises ticked off in the app, otherwise from the plan of the day.
    private func assignUnit(kind recorded: SessionKind?, start: Date, end: Date) {
        let day = draft.day
        let exercises = (try? context.fetch(FetchDescriptor<ExerciseLog>(predicate: #Predicate { $0.day == day }))) ?? []
        let logs = (try? context.fetch(FetchDescriptor<CompletedSession>(predicate: #Predicate { $0.day == day }))) ?? []
        let loggedUnits = TrainingData.loggedUnits(logs).map(\.unit)
        match = SessionMatch.match(
            kind: recorded ?? .gym, start: start, end: end,
            entries: exercises.map { SessionMatch.Entry(unit: $0.planUnit, sessionID: $0.sessionID, enteredAt: $0.createdAt) },
            loggedUnits: loggedUnits,
            planned: PlanEvaluation.suggestedUnit(on: day, kind: recorded, plan: PlanStore.shared.currentDocument, loggedUnits: loggedUnits)
        )
        if let match { selectPlanUnit(match.unit) }
    }

    // MARK: Unit

    /// What was trained, found by the app; the menu corrects it if needed.
    private var unitRow: some View {
        HStack(spacing: Theme.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(unitTitle)
                    .font(.cardTitle)
                    .foregroundStyle(Theme.text)
                Text(unitDetail)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: Theme.s)
            Menu(planUnit == nil ? "Wählen" : "Ändern") {
                Picker("Einheit", selection: Binding(get: { planUnit }, set: { unit in
                    match = nil
                    selectPlanUnit(unit)
                })) {
                    ForEach(SessionScales.planUnits, id: \.self) { Text(SessionScales.unitTitle($0)).tag(String?.some($0)) }
                }
            }
            .font(.bodyText.weight(.semibold))
            .frame(minHeight: Theme.touch)
        }
    }

    private var unitTitle: String {
        if let id = match?.sessionID,
           let session = PlanStore.shared.currentDocument?.weeks.flatMap(\.sessions).first(where: { $0.id == id }) {
            return session.title
        }
        return planUnit.map(SessionScales.unitTitle) ?? kind.title
    }

    private var unitDetail: String {
        let time = fromHealth ? MetricsFormat.timeRange(start, start.addingTimeInterval(Double(durationMin) * 60)) : nil
        let source: String? = switch match?.source {
        case .tracked, .trackedSameDay: "Aus deinem Training"
        case .plan: "Laut Plan"
        case .kind: "Von der Uhr erkannt"
        case nil: planUnit == nil ? "Nicht zugeordnet" : nil
        }
        return [time, source].compactMap { $0 }.joined(separator: " · ")
    }

    /// The plan unit decides the kind and, for handball, match or practice.
    private func selectPlanUnit(_ unit: String?) {
        planUnit = unit
        guard let unit else { return }
        kind = SessionScales.kind(forPlanUnit: unit)
        switch unit {
        case "Spiel": matchIndex = 1
        case "Handball": matchIndex = 0
        default: matchIndex = nil
        }
    }

    private func painRow(_ title: String, value: Binding<Int?>) -> some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.bodyText.weight(.medium))
                Spacer()
                Text(value.wrappedValue.map { "\($0) · \(QuestionCatalog.painLabel($0))" } ?? "Offen")
                    .font(.bodyText.weight(value.wrappedValue == nil ? .regular : .semibold))
                    .foregroundStyle(value.wrappedValue == nil ? Theme.textSecondary : Theme.primary)
            }
            ScaleSlider(range: 0...10, value: value, low: "keine", high: "stärkste vorstellbar")
        }
        .padding(.vertical, 4)
    }

    private func deleteEntry() {
        guard let existing = draft.existing else { return }
        context.delete(existing)
        finish(undoOnFailure: true)
    }

    /// Closes the form once the change is stored; otherwise it stays open with a message.
    private func finish(undoOnFailure: Bool = false) {
        if let message = context.saveMessage(undoOnFailure: undoOnFailure) {
            saveError = message
            return
        }
        Haptics.success()
        dismiss()
    }

    /// Also drops an entry whose saving failed before.
    private func discard() {
        if context.hasChanges { context.rollback() }
        dismiss()
    }

    private func hideWorkout() {
        guard let suggested = draft.suggested else { return }
        let ids = suggested.workoutIDs
        let workouts = (try? context.fetch(FetchDescriptor<HealthWorkout>(predicate: #Predicate { ids.contains($0.healthID) }))) ?? []
        for workout in workouts { workout.isHidden = true }
        if let existing = draft.existing { context.delete(existing) }
        finish(undoOnFailure: true)
    }

    private func save() {
        let end = start.addingTimeInterval(Double(durationMin) * 60)
        let session = draft.existing ?? created ?? {
            let new = CompletedSession(
                day: draft.day,
                start: start,
                end: end,
                kind: kind,
                durationMin: durationMin,
                workoutIDs: draft.suggested?.workoutIDs ?? []
            )
            context.insert(new)
            created = new
            return new
        }()
        session.kind = kind.rawValue
        session.planUnit = planUnit
        session.start = start
        session.end = draft.suggested?.end ?? end
        session.durationMin = durationMin
        session.sessionRPE = rpe
        session.isMatch = kind == .handball ? matchIndex.map { $0 == 1 } : nil
        session.throwVolume = kind == .handball ? throwVolume : nil
        session.minutesPlayed = kind == .handball && matchIndex == 1 ? minutesPlayed : nil
        session.kneePainLeft = kneeLeft
        session.kneePainRight = kneeRight
        session.shoulderPainLeft = shoulderLeft
        session.shoulderPainRight = shoulderRight
        session.elbowPain = elbow
        let shoulderHurt = (shoulderLeft ?? 0) > 0 || (shoulderRight ?? 0) > 0
        session.shoulderTriggers = shoulderHurt ? shoulderTriggers.sorted().map { SessionScales.shoulderTriggers[$0] } : []
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        session.note = trimmed.isEmpty ? nil : trimmed
        session.scalesVersion = SessionScales.version
        session.updatedAt = .now
        finish()
    }
}
