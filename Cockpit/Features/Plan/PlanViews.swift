import SwiftUI

// MARK: - Daily card

/// "Plan heute" on the daily card: today's planned sessions with their exercises, active rule hints
/// and the knee light. Hints only; the app decides nothing.
struct PlanCard: View {
    let plan: PlanDocument
    let day: Date
    let isToday: Bool
    let readiness: PlanReadiness
    let done: Set<String>
    /// Entered exercises up to this day (sessions can be split over several days).
    var rows: [TrainingLogRow] = []
    var openWeek: () -> Void = {}
    /// `nil` hides "Training starten" (e.g. on future days).
    var openLog: ((PlanSession) -> Void)?

    var body: some View {
        let week = plan.week(containing: day)
        let sessions = plan.sessions(on: day)
        let rules = PlanEvaluation.activeRules(plan, readiness: readiness)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label(isToday ? "Plan heute" : "Plan", systemImage: "list.bullet.clipboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Spacer()
                HStack(spacing: 6) {
                    PainLightChip(joint: "Knie", light: readiness.kneeLight)
                    PainLightChip(joint: "Schulter", light: readiness.shoulderLight)
                }
            }

            if let week {
                ForEach(rules) { rule in
                    HintRow(text: rule.text, systemImage: "exclamationmark.triangle.fill", tint: .orange)
                }

                if sessions.isEmpty {
                    Text("Heute frei laut Plan.")
                        .font(.body.weight(.medium))
                } else {
                    ForEach(sessions) { session in
                        PlanSessionBlock(session: session, plan: plan, readiness: readiness, isDone: done.contains(session.id),
                                         logged: logged(for: session), referenceDay: day,
                                         openLog: openLog.map { open in { open(session) } })
                        if session.id != sessions.last?.id { Divider() }
                    }
                }

                let open = PlanEvaluation.openSessions(in: week, day: day, done: done, rows: rows)
                if !open.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Noch offen diese Woche")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(open) { session in
                            OpenSessionRow(session: session, day: day,
                                           progress: PlanEvaluation.progress(of: session, rows: rows),
                                           open: openLog.map { open in { open(session) } })
                        }
                    }
                }

                Button(action: openWeek) {
                    HStack {
                        Text("Woche \(week.label) ansehen")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                    }
                    .font(.subheadline.weight(.medium))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            } else {
                outdated
            }
        }
        .card()
    }

    private func logged(for session: PlanSession) -> [String: TrainingLogRow] {
        Dictionary(rows.filter { $0.sessionID == session.id }.map { ($0.itemID, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    @ViewBuilder
    private var outdated: some View {
        if let last = plan.lastDay(), last < day {
            Text("Der geladene Plan endet am \(last.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(ExplorerFormat.locale))).")
                .font(.body.weight(.medium))
            Text("Neuen Plan laden: Daten → Trainingsplan → Plan laden.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            Text("Für diesen Tag steht nichts im Plan.")
                .font(.body.weight(.medium))
        }
    }
}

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
            HStack(spacing: 10) {
                UnitBadge(unit: session.unit)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if open != nil {
                    Image(systemName: progress.isStarted ? "play.circle.fill" : "play.circle")
                        .font(.title3)
                        .foregroundStyle(session.kind.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(open == nil)
    }

    private var detail: String {
        var parts: [String] = []
        if let planned = session.plannedDay() {
            let weekday = planned.formatted(.dateTime.weekday(.abbreviated).locale(ExplorerFormat.locale))
            parts.append(planned < day ? "war für \(weekday) geplant" : "geplant \(weekday)")
        } else {
            parts.append("flexibel")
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
    var openLog: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                UnitBadge(unit: session.unit, large: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title)
                        .font(.headline)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isDone {
                    StatusChip(text: "erledigt", tint: .green)
                }
            }

            if let note = session.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !session.items.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(session.items) { item in
                        PlanItemRow(item: item, exercise: plan.exercise(item.exercise), readiness: readiness, logged: logged[item.id],
                                    referenceDay: referenceDay)
                    }
                }
            }

            if let openLog, !session.items.isEmpty {
                let total = session.items.filter { !$0.isDropped }.count
                Button(action: openLog) {
                    Label(logged.isEmpty ? "Training starten" : "Weiter · \(logged.count) von \(total)",
                          systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(session.kind.tint)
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
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            marker
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .strikethrough(item.isDropped)
                        .foregroundStyle(item.isDropped || state == .violated ? .secondary : .primary)
                    if let superset = item.superset {
                        Text("Superset \(superset.uppercased())")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: .capsule)
                    }
                }
                let detail = PlanFormat.detail(item, exercise: exercise)
                if !detail.isEmpty && !item.isDropped {
                    Text(detail)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let note = item.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                conditionLine(state)
                if let logged {
                    Label(loggedText(logged), systemImage: logged.status == .skipped ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(logged.status == .skipped ? Color.secondary : Color.green)
                }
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
    private var marker: some View {
        if item.isCore {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 8, height: 8)
                .accessibilityLabel("Pflicht")
        } else {
            Circle()
                .strokeBorder(Color.secondary, lineWidth: 1.2)
                .frame(width: 8, height: 8)
                .accessibilityLabel("optional")
        }
    }

    @ViewBuilder
    private func conditionLine(_ state: ConditionState?) -> some View {
        if let requires = item.requires, !requires.isEmpty, !item.isDropped {
            let condition = "nur bei " + requires.map(PlanFormat.condition).joined(separator: " und ")
            switch state {
            case .violated:
                HintRow(text: item.alternative ?? "Heute nicht wie geplant (\(condition))",
                        systemImage: "exclamationmark.triangle.fill", tint: .orange, small: true)
            case .open:
                HintRow(text: "Morgen-Check offen · \(condition)", systemImage: "questionmark.circle", tint: .secondary, small: true)
            case .met:
                EmptyView()
            case nil:
                Text(condition)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct HintRow: View {
    let text: String
    let systemImage: String
    let tint: Color
    var small = false

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
        }
        .font(small ? .caption : .footnote)
    }
}

/// Capsule with the plan unit, coloured by session kind.
struct UnitBadge: View {
    let unit: String
    var large = false

    var body: some View {
        let tint = SessionScales.kind(forPlanUnit: unit).tint
        Text(unit)
            .font((large ? Font.subheadline : .caption).weight(.bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, large ? 9 : 7)
            .padding(.vertical, large ? 5 : 2)
            .frame(minWidth: large ? 34 : 0)
            .background(tint.opacity(0.16), in: .rect(cornerRadius: large ? 9 : 6))
    }
}

/// "Knie Grün", "Schulter Gelb", "Knie offen" (morning check missing).
struct PainLightChip: View {
    let joint: String
    let light: PainLight?

    var body: some View {
        switch light {
        case .green: StatusChip(text: "\(joint) Grün", tint: .green)
        case .yellow: StatusChip(text: "\(joint) Gelb", tint: .yellow)
        case .red: StatusChip(text: "\(joint) Rot", tint: .red)
        case nil: StatusChip(text: "\(joint) offen", tint: .gray)
        }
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
                    VStack(alignment: .leading, spacing: 4) {
                        if let phase = plan.phase {
                            Text(phase.title.uppercased())
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(week.title ?? week.label)
                            .font(.headline)
                        if let note = week.note {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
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
                                .font(.footnote)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Keine Woche im Plan", systemImage: "calendar")
            }
        }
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
        VStack(spacing: 12) {
            ForEach(workouts) { workout in
                if workout.id != workouts.first?.id { Divider() }
                row(workout)
            }
        }
        .card()
    }

    private func row(_ workout: ActiveWorkout) -> some View {
        let tint = SessionScales.kind(forPlanUnit: workout.unit).tint
        return Button {
            resume(workout)
        } label: {
            HStack(spacing: 12) {
                UnitBadge(unit: workout.unit, large: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    HStack(spacing: 4) {
                        if let timerStart = workout.timerStart {
                            Text("läuft ·")
                            Text(timerStart, style: .timer)
                                .monospacedDigit()
                            if let end = workout.restEndsAt, end > .now {
                                Text("· Pause")
                                Text(timerInterval: Date.now...end, countsDown: true)
                                    .monospacedDigit()
                            }
                        } else {
                            Text("pausiert · \(WorkoutFormat.duration(workout.elapsed()))")
                                .monospacedDigit()
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Text(workout.isRunning ? "Öffnen" : "Weiter")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(workout.isRunning ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.15)), in: .capsule)
                    .foregroundStyle(workout.isRunning ? Color.white : tint)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Orange card on the daily card when the app signature expires within two days.
struct ExpiryCard: View {
    let expiresAt: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "clock.badge.exclamationmark.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text("App läuft \(expiresAt.formatted(.dateTime.weekday(.wide).hour().minute().locale(ExplorerFormat.locale))) ab")
                    .font(.subheadline.weight(.semibold))
                Text("Vorher am Mac scripts/deploy-device.sh ausführen. Die Daten bleiben erhalten.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }
}
