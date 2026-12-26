import SwiftUI

/// A session of the week still to do: missed, flexible, later or started on another day.
struct OpenSessionRow: View {
    let session: PlanSession
    let day: Date
    let progress: SessionProgress
    var open: (() -> Void)?

    var body: some View {
        Button {
            open?()
        } label: {
            HStack(spacing: Theme.m) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.title)
                        .font(.bodyText)
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: Theme.s)
                UnitBadge(unit: session.unit)
                if open != nil {
                    Text(progress.isStarted ? "Weiter" : "Starten")
                        .font(.bodyText.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(open == nil)
    }

    private var detail: String {
        var parts: [String] = []
        if let planned = session.plannedDay() {
            let weekday = planned.formatted(.dateTime.weekday(.abbreviated).locale(ExplorerFormat.locale))
            parts.append(planned < day ? "War \(weekday) geplant" : "Geplant \(weekday)")
        } else {
            parts.append("Flexibel")
        }
        if progress.isStarted {
            parts.append("\(progress.entered) von \(progress.total) eingetragen")
        } else if let priority = session.priority {
            parts.append("Prio \(priority)")
        }
        return parts.joined(separator: " · ")
    }
}

/// One planned session: unit, title, meta line and its exercises.
struct PlanSessionBlock: View {
    let session: PlanSession
    let plan: PlanDocument
    /// `nil` outside the day itself: conditions are listed, not judged.
    let readiness: PlanReadiness?
    var isDone = false
    /// Entered values by item id.
    var logged: [String: TrainingLogRow] = [:]
    /// Entries from other days get their weekday.
    var referenceDay: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            HStack(alignment: .top, spacing: Theme.s) {
                VStack(alignment: .leading, spacing: Theme.xs) {
                    Text(session.title)
                        .font(.cardTitle)
                        .foregroundStyle(Theme.text)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: Theme.s)
                if isDone { StatusText(text: "Erledigt", tone: .good) }
                if session.unit != session.title { UnitBadge(unit: session.unit) }
            }

            if let readiness, !session.items.isEmpty { JointLights(knee: readiness.kneeLight, shoulder: readiness.shoulderLight) }

            if let note = session.note {
                Text(note)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !session.items.isEmpty {
                VStack(alignment: .leading, spacing: Theme.m) {
                    ForEach(session.items) { item in
                        PlanItemRow(item: item, exercise: plan.exercise(item.exercise), readiness: readiness, logged: logged[item.id],
                                    referenceDay: referenceDay)
                    }
                }
            }
        }
    }

    private var meta: String {
        var parts: [String] = []
        let core = session.items.filter { $0.isCore && !$0.isDropped }.count
        if core > 0 { parts.append("\(core) Pflicht") }
        let optional = session.items.filter { !$0.isCore && !$0.isDropped }.count
        if optional > 0 { parts.append("\(optional) optional") }
        if let minutes = session.durationMin { parts.append("ca. \(minutes) min") }
        if let priority = session.priority { parts.append("Prio \(priority)") }
        return parts.joined(separator: " · ")
    }
}

struct PlanItemRow: View {
    let item: PlanItem
    let exercise: PlanExercise?
    let readiness: PlanReadiness?
    var logged: TrainingLogRow?
    var referenceDay: Date?

    var body: some View {
        let state = readiness.map { PlanEvaluation.state(of: item.requires, readiness: $0) }
        HStack(alignment: .firstTextBaseline, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text(title)
                    .font(.bodyText)
                    .strikethrough(item.isDropped)
                    .foregroundStyle(item.isDropped || state == .violated ? Theme.textSecondary : Theme.text)
                let tags = [item.isCore || item.isDropped ? nil : "Optional", item.superset.map { "Superset \($0.uppercased())" }].compactMap { $0 }
                let detail = PlanFormat.detail(item, exercise: exercise)
                if !(tags.isEmpty && detail.isEmpty) && !item.isDropped {
                    Text((tags + (detail.isEmpty ? [] : [detail])).joined(separator: " · ").unitsKeptTogether)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let note = item.note {
                    Text(note)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                conditionLine(state)
            }
            Spacer(minLength: Theme.s)
            if let logged {
                StatusText(text: loggedText(logged), tone: logged.status == .skipped ? .neutral : .good)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        let name = exercise?.name ?? item.exercise
        return [name, PlanFormat.roleTitle(item.role)].compactMap { $0 }.joined(separator: " · ")
    }

    private func loggedText(_ row: TrainingLogRow) -> String {
        let summary = ExerciseEntryLogic.summary(row)
        guard let referenceDay, !Calendar.current.isDate(row.day, inSameDayAs: referenceDay) else { return summary }
        return row.day.formatted(.dateTime.weekday(.abbreviated).locale(ExplorerFormat.locale)) + " · " + summary
    }

    @ViewBuilder
    private func conditionLine(_ state: ConditionState?) -> some View {
        if let requires = item.requires, !requires.isEmpty, !item.isDropped {
            let condition = "nur bei " + requires.map(PlanFormat.condition).joined(separator: " und ")
            switch state {
            case .violated:
                HintRow(text: item.alternative ?? "Heute nicht wie geplant (\(condition))", tone: .caution)
            case .open:
                HintRow(text: "Morgen-Check offen, \(condition)", tone: .neutral)
            case .met:
                EmptyView()
            case nil:
                Text(condition)
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

/// Hint with a warning or question symbol in the tone of its meaning.
struct HintRow: View {
    let text: String
    let tone: StatusTone

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: tone == .neutral ? "questionmark.circle" : "exclamationmark.triangle.fill")
                .foregroundStyle(tone.mark)
        }
        .font(.detail)
    }
}

/// Plan unit as a neutral badge.
struct UnitBadge: View {
    let unit: String

    var body: some View {
        Text(unit)
            .font(.detail.weight(.semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .padding(.horizontal, Theme.s)
            .padding(.vertical, Theme.xs)
            .background(Theme.inset, in: .rect(cornerRadius: Theme.badgeRadius))
            .accessibilityLabel("Einheit \(unit)")
    }
}

extension PlanFormat {
    /// e.g. "Schulter morgens ≤ 2", "Knie-Ampel Grün".
    nonisolated static func condition(_ condition: PlanCondition) -> String {
        let lights: [String: String] = [PlanMetric.kneeLight.rawValue: "Knie-Ampel", PlanMetric.shoulderLight.rawValue: "Schulter-Ampel"]
        if let light = lights[condition.metric] {
            switch (condition.min, condition.max) {
            case (_, 0?): return "\(light) Grün"
            case (_, 1?): return "\(light) höchstens Gelb"
            case (1?, nil): return "\(light) Gelb oder Rot"
            case (2?, nil): return "\(light) Rot"
            default: return light
            }
        }
        let name = switch PlanMetric(rawValue: condition.metric) {
        case .kneeMorning: "Knie morgens"
        case .shoulderMorning: "Schulter morgens"
        case .elbowMorning: "Ellenbogen morgens"
        case .backMorning: "Rücken morgens"
        case .soreness: "Muskelkater"
        case .kneeLight, .shoulderLight, nil: condition.metric
        }
        switch (condition.min, condition.max) {
        case let (min?, max?): return "\(name) \(number(min))–\(number(max))"
        case let (min?, nil): return "\(name) ≥ \(number(min))"
        case let (nil, max?): return "\(name) ≤ \(number(max))"
        case (nil, nil): return name
        }
    }
}

// MARK: - Week

/// All days of a plan week with their sessions; undated sessions under "Flexibel".
struct PlanWeekView: View {
    let plan: PlanDocument
    let today: Date
    /// Morning values of `today`; `nil` lists conditions without judging them.
    let readiness: PlanReadiness?
    let done: (PlanWeek) -> Set<String>
    @State private var weekID: String?

    var body: some View {
        let weeks = plan.weeks
        let week = weeks.first { $0.id == weekID } ?? plan.week(containing: today) ?? weeks.first

        List {
            if let week {
                Section {
                    VStack(alignment: .leading, spacing: Theme.xs) {
                        if let phase = plan.phase {
                            Text(phase.title)
                                .font(.detail.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Text(week.title ?? week.label)
                            .font(.cardTitle)
                        if let note = week.note {
                            Text(note)
                                .font(.detail)
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 4)
                }

                let doneIDs = done(week)
                ForEach(days(of: week), id: \.self) { day in
                    let sessions = week.sessions.filter { $0.plannedDay() == day }
                    Section {
                        if sessions.isEmpty {
                            Text("frei")
                                .foregroundStyle(Theme.textSecondary)
                        }
                        ForEach(sessions) { session in
                            PlanSessionBlock(session: session, plan: plan, readiness: day == today ? readiness : nil,
                                             isDone: doneIDs.contains(session.id))
                                .padding(.vertical, 4)
                        }
                    } header: {
                        Text(day.formatted(.dateTime.weekday(.wide).day().month(.twoDigits).locale(ExplorerFormat.locale))
                             + (day == today ? " · heute" : ""))
                    }
                }

                let flexible = week.sessions.filter { $0.plannedDate == nil }
                if !flexible.isEmpty {
                    Section("Flexibel") {
                        ForEach(flexible) { session in
                            PlanSessionBlock(session: session, plan: plan, readiness: nil, isDone: doneIDs.contains(session.id))
                                .padding(.vertical, 4)
                        }
                    }
                }

                if !plan.rules.isEmpty {
                    Section("Regeln") {
                        ForEach(plan.rules) { rule in
                            Text(rule.text)
                                .font(.detail)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Keine Woche im Plan", systemImage: "calendar")
            }
        }
        .listDesign()
        .navigationTitle(week.map { "Woche \($0.label)" } ?? "Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if weeks.count > 1, let week, let index = weeks.firstIndex(of: week) {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Vorige Woche", systemImage: "chevron.left") { weekID = weeks[index - 1].id }
                        .disabled(index == 0)
                    Button("Nächste Woche", systemImage: "chevron.right") { weekID = weeks[index + 1].id }
                        .disabled(index == weeks.count - 1)
                }
            }
        }
    }

    private func days(of week: PlanWeek) -> [Date] {
        guard let start = week.startDay() else { return [] }
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }
}

/// Banner on "Heute" for started trainings: the running one with time and rest, paused ones with their time.
struct ActiveWorkoutCard: View {
    let workouts: [ActiveWorkout]
    let resume: (ActiveWorkout) -> Void

    var body: some View {
        VStack(spacing: Theme.m) {
            ForEach(workouts) { workout in
                if workout.id != workouts.first?.id { Divider() }
                row(workout)
            }
        }
        .card()
    }

    private func row(_ workout: ActiveWorkout) -> some View {
        Button {
            resume(workout)
        } label: {
            HStack(spacing: Theme.s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(workout.title)
                        .font(.cardTitle)
                        .foregroundStyle(Theme.text)
                    HStack(spacing: Theme.xs) {
                        if let timerStart = workout.timerStart {
                            Text("Läuft ·")
                            Text(timerStart, style: .timer)
                            if let end = workout.restEndsAt, end > .now {
                                Text("· Pause")
                                Text(timerInterval: Date.now...end, countsDown: true)
                            }
                        } else {
                            Text("Pausiert · \(WorkoutFormat.duration(workout.elapsed()))")
                        }
                    }
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: Theme.s)
                UnitBadge(unit: workout.unit)
                Image(systemName: "chevron.right")
                    .font(.detail.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(minHeight: Theme.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Warning on the daily card when the app signature expires within two days.
struct ExpiryCard: View {
    let expiresAt: Date

    var body: some View {
        HStack(alignment: .top, spacing: Theme.m) {
            Image(systemName: "clock.badge.exclamationmark.fill")
                .font(.cardTitle)
                .foregroundStyle(StatusTone.caution.mark)
            VStack(alignment: .leading, spacing: Theme.xs) {
                Text("App läuft \(expiresAt.formatted(.dateTime.weekday(.wide).hour().minute().locale(ExplorerFormat.locale))) ab")
                    .font(.bodyText.weight(.semibold))
                Text("Vorher am Mac scripts/deploy-device.sh ausführen. Die Daten bleiben.")
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }
}
