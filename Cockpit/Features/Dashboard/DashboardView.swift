import SwiftData
import SwiftUI

/// Start screen: the daily card plus Apple Health sync.
struct DashboardView: View {
    /// Switches the tab of the root view (e.g. from a value to its history).
    var openTab: (AppTab) -> Void = { _ in }
    let launcher: WorkoutLauncher

    private enum ActiveSheet: Identifiable {
        case metric(BaselineMetric)
        case checkIn(CheckInPhase, Date)
        case session(SessionDraft)

        var id: String {
            switch self {
            case .metric(let metric): "metric-\(metric.rawValue)"
            case .checkIn(let phase, let day): "checkIn-\(phase.rawValue)-\(day.timeIntervalSince1970)"
            case .session(let draft): "session-\(draft.id)"
            }
        }
    }

    /// Destructive actions wait for a confirmation.
    private enum PendingAction: Identifiable {
        case hide(TrainingRow)
        case delete(CompletedSession)

        var id: String {
            switch self {
            case .hide(let row): "hide-\(row.id)"
            case .delete(let log): "delete-\(log.id)"
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sync = HealthSync.shared
    @State private var planStore = PlanStore.shared
    private static let appExpiresAt = AppExpiry.expirationDate()
    @State private var sheet: ActiveSheet?
    @State private var pendingAction: PendingAction?
    @State private var now = Date.now
    /// `nil` = today.
    @State private var selectedDay: Date?
    /// Edge the next day slides in from.
    @State private var slideEdge: Edge = .trailing
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]
    @Query(sort: \HealthWorkout.start) private var workouts: [HealthWorkout]
    @Query(sort: \QuestionnaireEntry.day, order: .reverse) private var entries: [QuestionnaireEntry]
    @Query(sort: \CompletedSession.start) private var sessions: [CompletedSession]
    @Query private var exerciseLogs: [ExerciseLog]
    @State private var tracker = WorkoutTracker.shared
    @State private var showsSettings = false
    @State private var saveError: String?

    private var shownDay: Date { selectedDay ?? LocalDay.logicalToday(now) }

    private var content: DailyCardContent {
        DailyCardContent(
            now: now,
            day: selectedDay,
            days: days,
            workouts: workouts,
            entries: entries,
            sessions: sessions,
            plan: planStore.currentDocument,
            exerciseLogs: exerciseLogs,
            trainings: tracker.workouts,
            appExpiresAt: Self.appExpiresAt,
            syncState: sync.state,
            lastSync: sync.lastRun,
            requestAccess: { Task { await sync.requestAccess(context: context) } },
            retry: { Task { await sync.run(context: context) } },
            openMetric: { sheet = .metric($0) },
            openCheckIn: { sheet = .checkIn($0, shownDay) },
            openSession: { sheet = .session($0) },
            changeDay: changeDay,
            goToToday: { changeDay(to: nil) },
            answerMidday: { value in
                saveError = QuestionnaireEntry.setAnswer(value.map { .int($0) }, for: "energy_midday", phase: .midday,
                                                         day: shownDay, context: context)
                afterChange()
            },
            hideSession: { pendingAction = .hide($0) },
            deleteLog: { pendingAction = .delete($0) },
            openLink: openHistory,
            openTraining: { openTab(.training) },
            logPastSession: { launcher.open($0, day: shownDay) }
        )
    }

    var body: some View {
        let content = content
        NavigationStack {
            ScrollView {
                content
                    .id(shownDay)
                    .transition(reduceMotion ? .opacity : .push(from: slideEdge))
                    .padding(.horizontal, Theme.l)
                    .padding(.bottom, Theme.xl)
            }
            .simultaneousGesture(daySwipe)
            .sensoryFeedback(.selection, trigger: shownDay)
            .background(Theme.screenBackground)
            .safeAreaInset(edge: .top, spacing: 0) { AppBar { showsSettings = true } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let action = content.action {
                    ActionBar {
                        Button(action.title) { run(action) }
                            .buttonStyle(.primaryAction)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsSettings) { SettingsView() }
            .refreshable { await refresh() }
            .saveFailureAlert($saveError)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .metric(let metric):
                    MetricSheet(metric: metric, day: shownDay, days: days, entries: entries) {
                        self.sheet = nil
                        openHistory(.trends(TrendMetric(baseline: metric)))
                    }
                case .checkIn(let phase, let day): CheckInView(phase: phase, day: day)
                case .session(let draft): SessionLogView(draft: draft)
                }
            }
            .alert(confirmationTitle, isPresented: Binding(
                get: { pendingAction != nil },
                set: { if !$0 { pendingAction = nil } }
            ), presenting: pendingAction) { action in
                Button("Abbrechen", role: .cancel) {}
                switch action {
                case .hide(let row):
                    Button("Ausblenden", role: .destructive) { hide(row) }
                case .delete(let log):
                    Button("Löschen", role: .destructive) { delete(log) }
                }
            } message: { action in
                switch action {
                case .hide(let row):
                    Text(row.log == nil
                         ? "Das Workout bleibt in Apple Health, zählt in Cockpit aber nicht mehr mit. Wieder einblenden: Einstellungen → Gespeicherte Tage."
                         : "Das Workout bleibt in Apple Health, zählt in Cockpit aber nicht mehr mit. Der RPE-Eintrag dazu wird gelöscht.")
                case .delete:
                    Text("RPE, Notiz und weitere Angaben zu dieser Einheit werden gelöscht.")
                }
            }
            .task {
                await refresh()
                await askForRemindersIfUseful()
                await ReminderCenter.shared.refresh(context: context, inForeground: true)
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                selectedDay = nil
                Task { await refresh() }
            }
            .onChange(of: sheet == nil) { _, closed in
                // A saved check-in or session changes reminders and the export.
                if closed { afterChange() }
            }
        }
    }

    /// Horizontal swipe: to the left = next day, to the right = previous day. Vertical scrolling stays untouched.
    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > 70, abs(dx) > abs(dy) * 1.8 else { return }
                changeDay(dx < 0 ? 1 : -1)
            }
    }

    private var confirmationTitle: String {
        switch pendingAction {
        case .hide: "Workout ausblenden?"
        case .delete: "Eintrag löschen?"
        case nil: ""
        }
    }

    private func changeDay(_ offset: Int) {
        let today = LocalDay.logicalToday(now)
        guard let target = Calendar.current.date(byAdding: .day, value: offset, to: shownDay), target <= today else { return }
        changeDay(to: target == today ? nil : target)
    }

    private func changeDay(to day: Date?) {
        let target = day ?? LocalDay.logicalToday(now)
        guard target != shownDay else { return }
        slideEdge = target > shownDay ? .trailing : .leading
        withAnimation(.snappy(duration: 0.3)) { selectedDay = day }
    }

    // MARK: - Actions

    private func run(_ action: DayAction) {
        switch action {
        case .resume(let training): launcher.resume(training, plan: planStore.currentDocument)
        case .checkIn(let phase): sheet = .checkIn(phase, shownDay)
        case .load(let draft): sheet = .session(draft)
        case .start(let session, _): launcher.open(session, day: shownDay)
        }
    }

    private func openHistory(_ link: DashboardLink) {
        switch link {
        case .load:
            UserDefaults.standard.set(HistorySection.load.rawValue, forKey: HistorySection.storageKey)
        case .trends(let metric):
            UserDefaults.standard.set(HistorySection.body.rawValue, forKey: HistorySection.storageKey)
            UserDefaults.standard.set(metric.rawValue, forKey: TrendMetric.storageKey)
        }
        openTab(.history)
    }

    /// iOS asks for notifications only once the app has been used: after the first check-in.
    private func askForRemindersIfUseful() async {
        let count = (try? context.fetchCount(FetchDescriptor<QuestionnaireEntry>())) ?? 0
        guard count > 0 else { return }
        await ReminderCenter.shared.requestAuthorizationIfNeeded()
    }

    private func refresh() async {
        now = .now
        await sync.run(context: context)
        await ReminderCenter.shared.refresh(context: context, inForeground: scenePhase == .active)
        ExportService.shared.exportIfLinked(context: context)
        // Catches up a write that failed in the gym (e.g. offline).
        TrainingLogService.shared.exportIfLinked(context: context)
    }

    private func afterChange() {
        now = .now
        ExportService.shared.exportIfLinked(context: context)
        Task {
            await askForRemindersIfUseful()
            await ReminderCenter.shared.refresh(context: context, inForeground: true)
        }
    }

    private func hide(_ row: TrainingRow) {
        let ids = Set(row.workoutIDs)
        for workout in workouts where ids.contains(workout.healthID) {
            workout.isHidden = true
        }
        if let log = row.log { context.delete(log) }
        saveError = context.saveMessage(undoOnFailure: true)
        afterChange()
    }

    private func delete(_ log: CompletedSession) {
        context.delete(log)
        saveError = context.saveMessage(undoOnFailure: true)
        afterChange()
    }

}
