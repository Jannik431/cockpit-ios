import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Tab "Training": today's session, what is still open this week, the week and the plan file.
struct TrainingView: View {
    let launcher: WorkoutLauncher

    @Environment(\.scenePhase) private var scenePhase
    @State private var planStore = PlanStore.shared
    @State private var tracker = WorkoutTracker.shared
    @State private var today = LocalDay.logicalToday()
    @State private var showsImporter = false
    @Query(sort: \QuestionnaireEntry.day, order: .reverse) private var entries: [QuestionnaireEntry]
    @Query(sort: \CompletedSession.start) private var sessions: [CompletedSession]
    @Query private var exerciseLogs: [ExerciseLog]

    private var rows: [TrainingLogRow] { exerciseLogs.filter { $0.day <= today }.map(\.row) }

    var body: some View {
        let readiness = TrainingData.planReadiness(on: today, entries: entries, sessions: sessions)
        NavigationStack {
            Group {
                if let plan = planStore.currentDocument {
                    let dashboard = TrainingDashboard(plan: plan, day: today, readiness: readiness, done: done(plan), rows: rows,
                                                      trainings: tracker.workouts, open: { launcher.open($0, day: today) },
                                                      resume: { launcher.resume($0, plan: plan) })
                    ScrollView {
                        VStack(spacing: Theme.m) {
                            dashboard
                            planLinks(plan, readiness: readiness)
                        }
                        .padding(.horizontal, Theme.l)
                        .padding(.bottom, Theme.xl)
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if let main = dashboard.mainAction {
                            ActionBar { Button(main.title, action: main.run).buttonStyle(.primaryAction) }
                        }
                    }
                } else {
                    empty
                }
            }
            .background(Theme.screenBackground)
            .navigationTitle("Training")
            .planImporter(isPresented: $showsImporter)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { today = LocalDay.logicalToday() }
            }
        }
    }

    private func done(_ plan: PlanDocument) -> Set<String> {
        plan.week(containing: today).map { doneSessions(in: $0) } ?? []
    }

    private func doneSessions(in week: PlanWeek) -> Set<String> {
        PlanEvaluation.doneSessions(in: week, logs: TrainingData.loggedUnits(sessions), rows: rows)
    }

    private func planLinks(_ plan: PlanDocument, readiness: PlanReadiness) -> some View {
        VStack(spacing: 0) {
            NavigationLink {
                PlanWeekView(plan: plan, today: today, readiness: readiness, done: doneSessions)
            } label: {
                LinkRow(title: "Ganze Woche", detail: plan.week(containing: today).map { "Woche \($0.label)" })
            }
            Divider()
            NavigationLink {
                PlanView()
            } label: {
                LinkRow(title: "Plan laden oder wechseln",
                        detail: planStore.current.map { "Geladen \($0.importedAt.formatted(date: .abbreviated, time: .shortened))" })
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, -Theme.s)
        .card()
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Kein Trainingsplan", systemImage: "dumbbell")
        } description: {
            Text(planStore.decodeError.map { "Der geladene Plan ist nicht lesbar: \($0)" }
                 ?? "Lade die neueste Plan-Datei aus Google Drive. Sie bleibt auf dem iPhone, auch ohne Netz.")
        } actions: {
            Button("Plan laden") { showsImporter = true }
                .buttonStyle(.primaryAction)
                .frame(maxWidth: 280)
        }
    }
}

/// Title, optional detail and a chevron, at least 52 pt high.
struct LinkRow: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(spacing: Theme.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.bodyText)
                    .foregroundStyle(Theme.text)
                if let detail {
                    Text(detail)
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: Theme.s)
            Image(systemName: "chevron.right")
                .font(.detail.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

/// Content of the training tab without SwiftData, so it can be rendered with synthetic data.
struct TrainingDashboard: View {
    let plan: PlanDocument
    let day: Date
    let readiness: PlanReadiness
    let done: Set<String>
    /// Entered exercises up to this day (sessions can be split over several days).
    let rows: [TrainingLogRow]
    var trainings: [ActiveWorkout] = []
    var open: (PlanSession) -> Void = { _ in }
    var resume: (ActiveWorkout) -> Void = { _ in }

    struct MainAction {
        let title: String
        let run: () -> Void
    }

    /// Session behind the main action.
    private var mainSessionID: String? {
        (trainings.first(where: \.isRunning) ?? trainings.first)?.sessionID
            ?? plan.sessions(on: day).first { !$0.items.isEmpty && !done.contains($0.id) }?.id
    }

    /// Continue a started training, otherwise start today's next session.
    var mainAction: MainAction? {
        if let training = trainings.first(where: \.isRunning) ?? trainings.first {
            return MainAction(title: "Training fortsetzen") { resume(training) }
        }
        guard let session = plan.sessions(on: day).first(where: { !$0.items.isEmpty && !done.contains($0.id) }) else { return nil }
        let isStarted = PlanEvaluation.progress(of: session, rows: rows).isStarted
        return MainAction(title: isStarted ? "Training fortsetzen" : "Training starten") { open(session) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            if !trainings.isEmpty {
                ActiveWorkoutCard(workouts: trainings, resume: resume)
            }

            if let week = plan.week(containing: day) {
                let rules = PlanEvaluation.activeRules(plan, readiness: readiness)
                if !rules.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.s) {
                        ForEach(rules) { HintRow(text: $0.text, tone: .caution) }
                    }
                    .card()
                }

                let sessions = plan.sessions(on: day)
                if sessions.isEmpty {
                    EmptyStateCard(title: "Heute frei", text: "Für heute ist nichts geplant.")
                }
                ForEach(sessions) { session in
                    VStack(alignment: .leading, spacing: Theme.m) {
                        PlanSessionBlock(session: session, plan: plan, readiness: readiness, isDone: done.contains(session.id),
                                         logged: PlanEvaluation.logged(for: session, rows: rows), referenceDay: day)
                        // The main action covers one session; the others open from here.
                        if !session.items.isEmpty, session.id != mainSessionID {
                            Button(done.contains(session.id) ? "Einträge bearbeiten" : "Training starten") { open(session) }
                                .buttonStyle(.secondaryAction)
                        }
                    }
                    .card()
                }

                let openSessions = PlanEvaluation.openSessions(in: week, day: day, done: done, rows: rows)
                if !openSessions.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        CardHeader(title: "Noch offen diese Woche")
                            .padding(.bottom, Theme.xs)
                        ForEach(openSessions) { session in
                            if session.id != openSessions.first?.id { Divider() }
                            OpenSessionRow(session: session, day: day,
                                           progress: PlanEvaluation.progress(of: session, rows: rows)) { open(session) }
                        }
                    }
                    .card()
                }
            } else {
                EmptyStateCard(title: "Plan abgelaufen", text: PlanOutdated.text(plan, day: day))
            }
        }
    }
}

enum PlanOutdated {
    static func text(_ plan: PlanDocument, day: Date) -> String {
        guard let last = plan.lastDay(), last < day else { return "Für diesen Tag steht nichts im Plan." }
        let date = last.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(ExplorerFormat.locale))
        return "Der Plan endet am \(date). Lade den neuen Plan."
    }
}

/// "Heute": what is planned, in short. Leads to the training tab.
struct PlanTodayCard: View {
    let plan: PlanDocument
    let day: Date
    let readiness: PlanReadiness
    let done: Set<String>
    let rows: [TrainingLogRow]
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: Theme.m) {
                if let week = plan.week(containing: day) {
                    let sessions = plan.sessions(on: day)
                    if sessions.isEmpty { title("Heute frei") }
                    ForEach(sessions) { sessionRow($0) }

                    ForEach(PlanEvaluation.activeRules(plan, readiness: readiness)) { HintRow(text: $0.text, tone: .caution) }

                    VStack(alignment: .leading, spacing: Theme.xs) {
                        JointLights(knee: readiness.kneeLight, shoulder: readiness.shoulderLight)
                        let open = PlanEvaluation.openSessions(in: week, day: day, done: done, rows: rows).count
                        if open > 0 {
                            Text("\(open) \(open == 1 ? "Einheit" : "Einheiten") offen diese Woche")
                                .font(.detail)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                } else {
                    title("Kein Plan für diesen Tag")
                    Text(PlanOutdated.text(plan, day: day))
                        .font(.bodyText)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Öffnet Training")
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.cardTitle)
            .foregroundStyle(Theme.text)
    }

    private func sessionRow(_ session: PlanSession) -> some View {
        let progress = PlanEvaluation.progress(of: session, rows: rows)
        return HStack(alignment: .top, spacing: Theme.s) {
            VStack(alignment: .leading, spacing: Theme.xs) {
                title(session.title)
                let parts = [
                    progress.total == 0 ? nil
                        : progress.isStarted ? "\(progress.entered) von \(progress.total) Übungen" : "\(progress.total) Übungen",
                    session.durationMin.map { "ca. \($0) min" },
                ].compactMap { $0 }
                if !parts.isEmpty {
                    Text(parts.joined(separator: " · "))
                        .font(.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: Theme.s)
            if done.contains(session.id) { StatusText(text: "Erledigt", tone: .good) }
            if session.unit != session.title { UnitBadge(unit: session.unit) }
        }
    }
}

/// "Knie Grün · Schulter Gelb"; anything but green is coloured.
struct JointLights: View {
    let knee: PainLight?
    let shoulder: PainLight?

    var body: some View {
        HStack(spacing: Theme.m) {
            light("Knie", knee)
            light("Schulter", shoulder)
        }
        .font(.detail)
    }

    private func light(_ joint: String, _ light: PainLight?) -> some View {
        HStack(spacing: Theme.xs) {
            Circle()
                .fill(light?.tone.mark ?? Theme.track)
                .frame(width: 8, height: 8)
            Text("\(joint) \(light?.title ?? "offen")")
                .foregroundStyle(light.map { $0 == .green ? Theme.textSecondary : $0.tone.text } ?? Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension PlanEvaluation {
    /// Entered values of a session by item, the latest entry wins.
    static func logged(for session: PlanSession, rows: [TrainingLogRow]) -> [String: TrainingLogRow] {
        Dictionary(rows.filter { $0.sessionID == session.id }.map { ($0.itemID, $0) }, uniquingKeysWith: { _, latest in latest })
    }
}

// MARK: - Loading a plan file

extension View {
    /// File picker for `plan_*.json`; errors are shown, success is confirmed.
    func planImporter(isPresented: Binding<Bool>) -> some View {
        modifier(PlanImporter(isPresented: isPresented))
    }
}

private struct PlanImporter: ViewModifier {
    @Binding var isPresented: Bool
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.json, .data]) { result in
                do {
                    try PlanStore.shared.importPlan(from: result.get())
                    Haptics.success()
                } catch {
                    self.error = error.localizedDescription
                }
            }
            .alert("Plan nicht geladen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }), presenting: error) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
    }
}
