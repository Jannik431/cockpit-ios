import SwiftUI

/// Where the daily card can lead.
enum DashboardLink: Hashable {
    case load
    case trends(TrendMetric)
}

/// The daily card for one day, independent of SwiftData queries and HealthKit so it can be previewed and rendered with synthetic data.
struct DailyCardContent: View {
    let now: Date
    /// The day shown; `nil` = today (before 04:00 still yesterday).
    var day: Date?
    let days: [DailyMetrics]
    let workouts: [HealthWorkout]
    var entries: [QuestionnaireEntry] = []
    var sessions: [CompletedSession] = []
    var plan: PlanDocument?
    var exerciseLogs: [ExerciseLog] = []
    /// Started trainings (running or paused), shown as a banner on today.
    var trainings: [ActiveWorkout] = []
    /// Expiry of the app signature (free developer account), for the warning card.
    var appExpiresAt: Date?
    let syncState: HealthSync.State
    let lastSync: Date?
    var requestAccess: () -> Void = {}
    var retry: () -> Void = {}
    /// Details of one value (chart of the last days, sleep stages).
    var openMetric: (BaselineMetric) -> Void = { _ in }
    var openCheckIn: (CheckInPhase) -> Void = { _ in }
    var openSession: (SessionDraft) -> Void = { _ in }
    var changeDay: (Int) -> Void = { _ in }
    var goToToday: () -> Void = {}
    var answerMidday: (Int?) -> Void = { _ in }
    var hideSession: (TrainingRow) -> Void = { _ in }
    var deleteLog: (CompletedSession) -> Void = { _ in }
    var openLink: (DashboardLink) -> Void = { _ in }
    /// Leads to the training tab (plan, week, loading a plan).
    var openTraining: () -> Void = {}
    /// Enters a planned training for the shown past day.
    var logPastSession: (PlanSession) -> Void = { _ in }
    @AppStorage(HRVTile.Source.storageKey) private var hrvSource: HRVTile.Source = .zepp

    private var today: Date { LocalDay.logicalToday(now) }
    private var shownDay: Date { day ?? today }
    private var isToday: Bool { shownDay == today }
    private var dayMetrics: DailyMetrics? { days.first { $0.day == shownDay } }
    private var rows: [TrainingRow] { TrainingData.rows(on: shownDay, workouts: workouts, logs: sessions) }
    /// Entered exercises up to the shown day.
    private var exerciseRows: [TrainingLogRow] { exerciseLogs.filter { $0.day <= shownDay }.map(\.row) }

    /// Today's Health sessions that ended at least 30 minutes ago and have no RPE yet.
    private var pendingRPE: TrainingRow? {
        guard isToday else { return nil }
        return rows.first { row in
            row.suggested != nil && row.log?.sessionRPE == nil && row.end.addingTimeInterval(SessionScales.rpeDelay) <= now
        }
    }

    /// Morning readiness from the check-in, body values, joint lights and load (nil until the morning check has enough answers).
    private var dayForm: DayForm? {
        let calendar = Calendar.current
        guard let first = calendar.date(byAdding: .day, value: -DayFormCalculator.historyDays, to: shownDay) else { return nil }
        var morning: [Date: [String: Int]] = [:]
        for entry in entries where entry.phase == CheckInPhase.morning.rawValue && entry.day >= first && entry.day <= shownDay {
            morning[entry.day] = entry.answers.compactMapValues(\.intValue)
        }
        var body = [BaselineMetric.sleep, .restingHR].map {
            BaselineCalculator.assess($0, on: shownDay, values: DailyMetrics.values(for: $0, from: days))
        }
        // HRV from Zepp if measured today, otherwise from Apple Health.
        let zepp = BaselineCalculator.assess(.zeppRMSSD, on: shownDay, values: TrendMetric.zeppHRV.values(days: [], entries: entries))
        if case .available = zepp.status {
            body.append(zepp)
        } else {
            body.append(BaselineCalculator.assess(.hrv, on: shownDay, values: DailyMetrics.values(for: .hrv, from: days)))
        }
        let readiness = TrainingData.planReadiness(on: shownDay, entries: entries, sessions: sessions)
        let loadEntries = TrainingData.loadEntries(workouts: workouts, logs: sessions)
        let ratio = calendar.date(byAdding: .day, value: -1, to: shownDay).flatMap { yesterday in
            LoadMetrics.summary(loadEntries, today: yesterday, firstDay: loadEntries.map(\.day).min() ?? yesterday).ratio
        }
        return DayFormCalculator.assess(on: shownDay, morning: morning, body: body, knee: readiness.kneeLight,
                                        shoulder: readiness.shoulderLight, loadRatio: ratio)
    }

    /// Feelings still missing in the saved morning check of the shown day.
    private var missingFeelings: Int? {
        entries.first { $0.phase == CheckInPhase.morning.rawValue && $0.day == shownDay }
            .map { DayFormCalculator.missingFeelings(in: $0.answers.compactMapValues(\.intValue)) }
    }

    /// Finished sessions of the plan week.
    private var doneSessions: Set<String> {
        plan?.week(containing: shownDay).map {
            PlanEvaluation.doneSessions(in: $0, logs: TrainingData.loggedUnits(sessions), rows: exerciseRows)
        } ?? []
    }

    /// What is due now, for the fixed button at the bottom. Past days have none.
    var action: DayAction? {
        guard isToday else { return nil }
        let training = trainings.first(where: \.isRunning) ?? trainings.first
        let done = doneSessions
        let session = plan?.sessions(on: shownDay).first { !$0.items.isEmpty && !done.contains($0.id) }
        let answered = Set(entries.filter { $0.day == shownDay }.map(\.phase))
        let load = pendingRPE
        let next = DayActionKind.next(
            hour: now.timeIntervalSince(shownDay) / 3600,
            hasOpenTraining: training != nil,
            morningAnswered: answered.contains(CheckInPhase.morning.rawValue),
            hasPendingLoad: load != nil,
            hasOpenSession: session != nil,
            eveningAnswered: answered.contains(CheckInPhase.evening.rawValue)
        )
        switch next {
        case .resumeTraining: return training.map(DayAction.resume)
        case .morningCheck: return .checkIn(.morning)
        case .enterLoad:
            return load.map { .load(SessionDraft(day: shownDay, suggested: $0.suggested, existing: $0.log)) }
        case .startTraining:
            return session.map { .start($0, isStarted: PlanEvaluation.progress(of: $0, rows: exerciseRows).isStarted) }
        case .eveningCheck: return .checkIn(.evening)
        case nil: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            DaySwitcher(day: shownDay, today: today, syncState: syncState, lastSync: lastSync,
                        changeDay: changeDay, goToToday: goToToday)

            switch syncState {
            case .needsAuthorization:
                EmptyStateCard(title: "Apple Health verbinden",
                               text: "Cockpit liest Schlaf, HRV, Ruhepuls und Workouts. Es schreibt nichts, die Daten bleiben auf dem iPhone.",
                               actionTitle: "Zugriff erlauben", action: requestAccess)
            case .unavailable:
                EmptyStateCard(title: "Kein Apple Health", text: "Auf diesem Gerät gibt es keine Health-Daten.")
            case .failed(let message):
                EmptyStateCard(title: "Apple Health nicht lesbar", text: message, actionTitle: "Erneut versuchen", action: retry)
            case .idle, .importing:
                EmptyView()
            }

            if isToday, AppExpiry.needsWarning(expiresAt: appExpiresAt, now: now), let appExpiresAt {
                ExpiryCard(expiresAt: appExpiresAt)
            }

            DayFormCard(form: dayForm, missingAnswers: missingFeelings)

            if let plan {
                PlanTodayCard(
                    plan: plan,
                    day: shownDay,
                    readiness: TrainingData.planReadiness(on: shownDay, entries: entries, sessions: sessions),
                    done: doneSessions,
                    rows: exerciseRows,
                    open: openTraining
                )
                if !isToday {
                    ForEach(plan.sessions(on: shownDay).filter { !$0.items.isEmpty }) { session in
                        Button("\(session.title) \(doneSessions.contains(session.id) ? "bearbeiten" : "nachtragen")") { logPastSession(session) }
                            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    }
                }
            } else {
                EmptyStateCard(title: "Kein Trainingsplan", text: "Mit einem Plan siehst du hier, was heute dran ist.",
                               actionTitle: "Plan laden", action: openTraining)
            }

            CheckInCard(now: now, day: shownDay, entries: entries.filter { $0.day == shownDay },
                        open: openCheckIn, answerMidday: answerMidday)

            ValuesCard(rows: valueRows)
                .redacted(reason: syncState == .importing && days.isEmpty ? .placeholder : [])

            TrainingCard(rows: rows, now: now) { row in
                openSession(SessionDraft(day: shownDay, suggested: row.suggested, existing: row.log))
            } addManual: {
                openSession(SessionDraft(day: shownDay))
            } hide: { row in
                hideSession(row)
            } delete: { log in
                deleteLog(log)
            }
        }
    }

    // MARK: Values

    private var valueRows: [ValueRow] {
        let zepp = BaselineCalculator.assess(.zeppRMSSD, on: shownDay, values: TrendMetric.zeppHRV.values(days: [], entries: entries))
        let assessments = DailyMetrics.assessments(on: shownDay, from: days).map { $0.metric == .hrv && hrvSource == .zepp ? zepp : $0 }
        var result = assessments.map { assessment in
            ValueRow(assessment: assessment) { openMetric(assessment.metric) }
        }
        let weight = TrainingData.weightPoints(from: entries).filter { $0.day <= shownDay }
        result.append(ValueRow(title: "Gewicht", value: weight.last.map { "\(ExplorerFormat.number($0.kg)) kg" },
                               note: weightNote(weight)) { openLink(.trends(.weight)) })
        let load = LoadMetrics.summary(TrainingData.loadEntries(workouts: workouts, logs: sessions), today: shownDay,
                                       firstDay: firstTrainingDay)
        result.append(ValueRow(title: "Last 7 Tage", value: MetricsFormat.load(load.acute),
                               note: load.unrated > 0 ? "\(load.unrated) ohne RPE" : load.zone?.title ?? "Vergleich ab 28 Tagen",
                               tone: load.unrated > 0 ? .caution : load.zone?.tone ?? .neutral) { openLink(.load) })
        return result
    }

    private func weightNote(_ points: [WeightPoint]) -> String {
        guard let change = WeightTrend.weeklyChange(points) else { return points.isEmpty ? "Noch keine Wiegung" : "Trend im Aufbau" }
        return "\(change < 0 ? "−" : "+")\(ExplorerFormat.number(abs(change), digits: 1)) kg pro Woche"
    }

    private var firstTrainingDay: Date {
        (sessions.map(\.day) + workouts.map(\.day)).min() ?? shownDay
    }
}

/// The main action with what it needs to run.
enum DayAction {
    case resume(ActiveWorkout)
    case checkIn(CheckInPhase)
    case load(SessionDraft)
    case start(PlanSession, isStarted: Bool)

    var title: String {
        switch self {
        case .resume: "Training fortsetzen"
        case .checkIn(let phase): "\(phase.title) ausfüllen"
        case .load: "Belastung eintragen"
        case .start(_, let isStarted): isStarted ? "Training fortsetzen" : "Training starten"
        }
    }
}

/// "‹ Gestern, Montag 23. November ›" plus sync status.
private struct DaySwitcher: View {
    let day: Date
    let today: Date
    let syncState: HealthSync.State
    let lastSync: Date?
    let changeDay: (Int) -> Void
    let goToToday: () -> Void

    private var relative: String? {
        let offset = Calendar.current.dateComponents([.day], from: day, to: today).day ?? 0
        switch offset {
        case 0: return "Heute"
        case 1: return "Gestern"
        default: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.xs) {
                arrow("chevron.left", label: "Vorheriger Tag") { changeDay(-1) }
                VStack(spacing: 0) {
                    Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(ExplorerFormat.locale)))
                        .font(.bodyText.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center)
                    SyncIndicator(state: syncState, lastSync: day == today ? lastSync : nil, relative: relative)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                arrow("chevron.right", label: "Nächster Tag") { changeDay(1) }
                    .disabled(day >= today)
                    .opacity(day >= today ? 0.35 : 1)
            }
            if day < today {
                Button("Zurück zu heute", action: goToToday)
                    .buttonStyle(.secondaryAction)
                    .padding(.top, Theme.s)
            }
        }
        // The arrows line up with the card edges.
        .padding(.horizontal, -Theme.m)
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.cardTitle)
                .foregroundStyle(Theme.primary)
                .frame(width: Theme.touch, height: Theme.touch)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct SyncIndicator: View {
    let state: HealthSync.State
    let lastSync: Date?
    let relative: String?

    var body: some View {
        Text(text)
            .font(.detail)
            .foregroundStyle(Theme.textSecondary)
    }

    private var text: String {
        if state == .importing { return "Wird aktualisiert …" }
        let sync = lastSync.map { "Stand \($0.formatted(date: .omitted, time: .shortened))" }
        return [relative, sync].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct CheckInCard: View {
    let now: Date
    let day: Date
    let entries: [QuestionnaireEntry]
    let open: (CheckInPhase) -> Void
    let answerMidday: (Int?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(.morning)
            Divider()
            middayRow
            Divider()
            row(.evening)
        }
        .padding(.vertical, -Theme.s)
        .card()
    }

    private func isAvailable(_ phase: CheckInPhase) -> Bool {
        let startHour = switch phase {
        case .morning: 0
        case .midday: CheckInPhase.middayStartHour
        case .evening: CheckInPhase.eveningStartHour
        }
        let start = Calendar.current.date(byAdding: .hour, value: startHour, to: day) ?? day
        return now >= start || entries.contains { $0.phase == phase.rawValue }
    }

    private var middayRow: some View {
        let value = entries.first { $0.phase == CheckInPhase.midday.rawValue }?.answers["energy_midday"]?.intValue
        let available = isAvailable(.midday)
        return VStack(alignment: .leading, spacing: Theme.xs) {
            HStack {
                Text("Energie am Mittag")
                    .font(.bodyText)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: Theme.s)
                if value != nil {
                    StatusText(text: "Erledigt", tone: .good)
                } else {
                    Text(available ? "1 müde, 5 wach" : "Ab \(CheckInPhase.middayStartHour) Uhr")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(minHeight: available ? 28 : Theme.touch)
            if available {
                OptionButtons(options: (1...5).map(String.init), selection: Binding(
                    get: { value.map { $0 - 1 } },
                    set: { answerMidday($0.map { $0 + 1 }) }
                ))
            }
        }
        .padding(.vertical, available ? Theme.s : 0)
    }

    private func row(_ phase: CheckInPhase) -> some View {
        let entry = entries.first { $0.phase == phase.rawValue }
        let available = isAvailable(phase)
        let detail = status(entry: entry, phase: phase)

        return Button {
            open(phase)
        } label: {
            HStack(spacing: Theme.s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(phase.title)
                        .font(.bodyText)
                        .foregroundStyle(Theme.text)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: Theme.s)
                if entry?.isComplete == true {
                    StatusText(text: "Erledigt", tone: .good)
                } else if available {
                    Text(entry == nil ? "Ausfüllen" : "Fortsetzen")
                        .font(.bodyText.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                } else {
                    Text("Ab \(CheckInPhase.eveningStartHour) Uhr")
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.vertical, Theme.xs)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func status(entry: QuestionnaireEntry?, phase: CheckInPhase) -> String {
        guard let entry else { return "" }
        let answers = entry.answers
        let missing = QuestionCatalog.missing(answers, phase: phase).count
        let summary = Self.summary(answers, phase: phase)
        if missing > 0 { return "Noch \(missing) offen" + (summary.isEmpty ? "" : " · " + summary) }
        return summary
    }

    static func summary(_ answers: [String: AnswerValue], phase: CheckInPhase) -> String {
        var parts: [String] = []
        switch phase {
        case .morning:
            if let v = answers["sleep_quality"]?.intValue { parts.append("Schlaf \(v)") }
            if let v = answers["energy"]?.intValue { parts.append("Energie \(v)") }
            if let v = answers["training_motivation"]?.intValue { parts.append("Lust \(v)") }
        case .midday:
            break
        case .evening:
            if case .choice(let options) = QuestionCatalog.question("food_amount")?.kind,
               let index = answers["food_amount"]?.intValue, options.indices.contains(index) {
                parts.append("Essen \(options[index])")
            }
            if let v = answers["alcohol_drinks"]?.intValue { parts.append(v == 0 ? "kein Alkohol" : "\(v) Drinks") }
        }
        for question in QuestionCatalog.questions(for: phase) where question.kind == .pain {
            if let v = answers[question.id]?.intValue, v > 0 {
                parts.append("\(question.title) \(v)")
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// One value of the day: name, value, difference to the norm. Tapping shows more.
struct ValueRow: Identifiable {
    let title: String
    let value: String?
    let note: String
    let tone: StatusTone
    let open: () -> Void

    var id: String { title }

    init(title: String, value: String?, note: String, tone: StatusTone = .neutral, open: @escaping () -> Void) {
        self.title = title
        self.value = value
        self.note = note
        self.tone = tone
        self.open = open
    }

    init(assessment: MetricAssessment, open: @escaping () -> Void) {
        let note: String
        var tone = StatusTone.neutral
        switch assessment.status {
        case .available(let deviation):
            note = "\(MetricsFormat.difference(deviation.difference, for: assessment.metric)) · \(deviation.band.shortTitle)"
            if let impact = assessment.impact, impact.tone != .good { tone = impact.tone }
        case .missingValue: note = "Noch kein Wert"
        case .insufficientData: note = "Norm im Aufbau"
        }
        self.init(title: assessment.metric.shortTitle, value: assessment.value.map { MetricsFormat.value($0, for: assessment.metric) },
                  note: note, tone: tone, open: open)
    }
}

private struct ValuesCard: View {
    let rows: [ValueRow]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                Button(action: row.open) {
                    HStack(spacing: Theme.s) {
                        Text(row.title)
                            .font(.bodyText)
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: Theme.s)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(row.value ?? MetricsFormat.missing)
                                .font(.bodyText.weight(.semibold))
                                .foregroundStyle(Theme.text)
                            Text(row.note)
                                .font(.detail)
                                .foregroundStyle(row.tone.text)
                                .multilineTextAlignment(.trailing)
                        }
                        Image(systemName: "chevron.right")
                            .font(.detail.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, Theme.xs)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, -Theme.s)
        .card()
    }
}

/// Recorded sessions of the day with their RPE; more actions in a visible menu.
private struct TrainingCard: View {
    let rows: [TrainingRow]
    let now: Date
    let open: (TrainingRow) -> Void
    let addManual: () -> Void
    let hide: (TrainingRow) -> Void
    let delete: (CompletedSession) -> Void
    @Environment(\.isRenderedOffscreen) private var isRenderedOffscreen

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s) {
            CardHeader(title: "Einheiten")

            if rows.isEmpty {
                Text("Noch keine Einheit an diesem Tag.")
                    .font(.bodyText)
                    .foregroundStyle(Theme.textSecondary)
            }

            ForEach(rows) { row in
                HStack(spacing: 0) {
                    Button { open(row) } label: { rowView(row) }
                        .buttonStyle(.plain)
                    actions(row)
                }
                Divider()
            }

            Button("Einheit ohne Uhr", systemImage: "plus", action: addManual)
                .buttonStyle(.secondaryAction)
                .padding(.top, Theme.xs)
        }
        .card()
    }

    private var moreIcon: some View {
        Image(systemName: "ellipsis")
            .font(.cardTitle)
            .foregroundStyle(Theme.textSecondary)
            .frame(width: Theme.touch, height: Theme.touch)
            .contentShape(.rect)
            .padding(.trailing, -Theme.m)
    }

    @ViewBuilder
    private func actions(_ row: TrainingRow) -> some View {
        if isRenderedOffscreen {
            moreIcon
        } else {
            Menu {
                Button("Bearbeiten", systemImage: "pencil") { open(row) }
                if row.suggested != nil {
                    Button("Workout ausblenden", systemImage: "eye.slash", role: .destructive) { hide(row) }
                }
                if let log = row.log {
                    Button(row.suggested == nil ? "Einheit löschen" : "RPE-Eintrag löschen",
                           systemImage: "trash", role: .destructive) { delete(log) }
                }
            } label: {
                moreIcon
            }
            .accessibilityLabel("Weitere Aktionen")
        }
    }

    private func rowView(_ row: TrainingRow) -> some View {
        HStack(spacing: Theme.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title(row))
                    .font(.bodyText)
                    .foregroundStyle(Theme.text)
                Text(subtitle(row))
                    .font(.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.s)
            if let rpe = row.log?.sessionRPE {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("RPE \(rpe)")
                        .font(.bodyText.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    if let load = row.log?.load {
                        Text("Last \(load)")
                            .font(.detail)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            } else if row.end <= now {
                Text("RPE eintragen")
                    .font(.bodyText.weight(.semibold))
                    .foregroundStyle(Theme.primary)
            }
        }
        .frame(minHeight: Theme.touch)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func title(_ row: TrainingRow) -> String {
        guard let unit = row.log?.effectivePlanUnit, unit != "Sonstiges" else { return row.kind.title }
        return SessionScales.unitTitle(unit)
    }

    private func subtitle(_ row: TrainingRow) -> String {
        var parts = [MetricsFormat.timeRange(row.start, row.end), ExplorerFormat.duration(minutes: row.minutes)]
        if let count = row.suggested?.workoutIDs.count, count > 1 { parts.append("\(count) Teile") }
        if row.suggested == nil { parts.append("ohne Uhr") }
        if row.log?.isMatch == true, row.log?.minutesPlayed == nil { parts.append("Spielminuten fehlen") }
        return parts.joined(separator: " · ")
    }
}
