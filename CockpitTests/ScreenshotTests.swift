import SwiftUI
import Testing
@testable import Cockpit

/// Renders the daily card with synthetic data to PNG files, e.g. for the README.
/// Only runs when a target directory is given:
/// `TEST_RUNNER_SCREENSHOT_DIR=/path xcodebuild test ...`
@MainActor
struct ScreenshotTests {
    nonisolated private static let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"]

    @Test(.enabled(if: directory != nil), arguments: [ColorScheme.light, .dark])
    func dailyCard(scheme: ColorScheme) throws {
        let now = Calendar.current.date(bySettingHour: 21, minute: 15, second: 0, of: .now)!
        let content = DailyCardContent(
            now: now,
            days: PreviewData.days(endingAt: now),
            workouts: PreviewData.workouts(on: now),
            entries: PreviewData.entries(endingAt: now),
            sessions: PreviewData.sessions(on: now),
            plan: PreviewData.plan(on: now),
            exerciseLogs: PreviewData.exerciseLogs(on: now),
            syncState: .idle,
            lastSync: Calendar.current.date(bySettingHour: 7, minute: 42, second: 0, of: now)
        )
        let view = VStack(spacing: 0) {
            AppBar {}
            content
                .padding(.horizontal, Theme.l)
                .padding(.bottom, Theme.l)
            if let action = content.action {
                ActionBar { Button(action.title) {}.buttonStyle(.primaryAction) }
            }
        }
        .padding(.top, Theme.s)
        .frame(width: 393)
        .background(Theme.screenBackground)
        .environment(\.colorScheme, scheme)
        .environment(\.locale, Locale(identifier: "de_DE"))

        try render(view, name: "daily-card-\(scheme == .dark ? "dark" : "light")")
    }

    @Test(.enabled(if: directory != nil), arguments: [ColorScheme.light, .dark])
    func loadScreen(scheme: ColorScheme) throws {
        let now = Calendar.current.date(bySettingHour: 21, minute: 15, second: 0, of: .now)!
        let today = LocalDay.logicalToday(now)
        let sessions = PreviewData.history(endingAt: now) + PreviewData.sessions(on: now)
        let workouts = PreviewData.workouts(on: now)
        let entries = TrainingData.loadEntries(workouts: workouts, logs: sessions)
        let view = LoadDashboard(
            entries: entries,
            knee: TrainingData.kneePain(entries: PreviewData.entries(endingAt: now, count: 30), sessions: sessions),
            today: today,
            firstDay: entries.map(\.day).min() ?? today
        )
        try render(screen(history(.load, view), title: "Verlauf", scheme: scheme), name: "load-\(scheme == .dark ? "dark" : "light")")
    }

    @Test(.enabled(if: directory != nil), arguments: [ColorScheme.light, .dark])
    func trendsScreen(scheme: ColorScheme) throws {
        let now = Calendar.current.date(bySettingHour: 21, minute: 15, second: 0, of: .now)!
        let view = TrendsDashboard(
            days: PreviewData.days(endingAt: now, count: 120),
            entries: PreviewData.entries(endingAt: now, count: 120),
            today: LocalDay.logicalToday(now),
            metric: .constant(.zeppHRV)
        )
        try render(screen(history(.body, view), title: "Verlauf", scheme: scheme), name: "trends-\(scheme == .dark ? "dark" : "light")")
    }

    @Test(.enabled(if: directory != nil), arguments: [ColorScheme.light, .dark])
    func trainingScreen(scheme: ColorScheme) throws {
        let now = Calendar.current.date(bySettingHour: 17, minute: 15, second: 0, of: .now)!
        let today = LocalDay.logicalToday(now)
        let plan = PreviewData.plan(on: now)
        let entries = PreviewData.entries(endingAt: now)
        let view = TrainingDashboard(plan: plan, day: today,
                                     readiness: TrainingData.planReadiness(on: today, entries: entries, sessions: []),
                                     done: [], rows: PreviewData.exerciseLogs(on: now).map(\.row))
        try render(screen(view, title: "Training", scheme: scheme), name: "training-\(scheme == .dark ? "dark" : "light")")
    }

    private func history(_ section: HistorySection, _ content: some View) -> some View {
        VStack(spacing: Theme.m) {
            SegmentedTabs(options: HistorySection.allCases.map { .init(value: $0, title: $0.title) }, selection: .constant(section))
            content
        }
    }

    /// Review renders (git-ignored): summary after a training, weight trend, multi-choice symptoms.
    @Test(.enabled(if: directory != nil))
    func workoutReview() throws {
        let now = Calendar.current.date(bySettingHour: 21, minute: 15, second: 0, of: .now)!
        let summary = WorkoutSummary(
            sessionID: "w17-a", unit: "A", title: "Beine schwer + Zug", day: now, startedAt: now, sessionDuration: 3120,
            totalDuration: 3720, units: ["A", "C"],
            exercises: [
                .init(id: "1", unit: "A", name: "Aufwärmen", detail: "erledigt", volumeKg: nil, isBest: false, skipped: false),
                .init(id: "2", unit: "A", name: "Trap Bar · Top-Set", detail: "122,5 kg · 5/5 · RIR 1", volumeKg: 1225, isBest: true, skipped: false),
                .init(id: "3", unit: "A", name: "Klimmzug (Gesamtlast)", detail: "92,5 kg · 6/5/5 · RIR 2", volumeKg: 1480, isBest: false, skipped: false),
                .init(id: "4", unit: "A", name: "Split Squat", detail: "40 kg · 10/9 · RIR 2", volumeKg: 760, isBest: false, skipped: false),
                .init(id: "5", unit: "C", name: "Bizeps LH/KH", detail: "27,5 kg · 12/10 · RIR 1", volumeKg: 605, isBest: false, skipped: false),
                .init(id: "6", unit: "A", name: "Nordic", detail: "entfallen", volumeKg: nil, isBest: false, skipped: true),
            ],
            sets: 12, volumeKg: 4070, increases: ["Trap Bar · Top-Set: 125 kg (+2,5)"], needsManualLoad: true)
        try render(screen(WorkoutSummaryView(summary: summary, enterLoad: {}).content, title: "", scheme: .light), name: "workout-summary")

        let weight = TrendsDashboard(days: PreviewData.days(endingAt: now, count: 120),
                                     entries: PreviewData.entries(endingAt: now, count: 120),
                                     today: LocalDay.logicalToday(now), metric: .constant(.weight))
        try render(screen(weight, title: "Trends", scheme: .light), name: "workout-weight")

        let form = DayForm(level: .easy, signals: [
            DaySignal(id: "sleep", text: "Schlaf 5:40 h (−1:10)", strength: .clear, kind: .body),
            DaySignal(id: "energy", text: "Energie 3 (sonst 5)", strength: .slight, kind: .feeling),
            DaySignal(id: "Knie", text: "Knie Gelb", strength: .slight, kind: .joint),
        ], points: 4)
        let lifts = [
            PerformanceForm.Lift(exerciseID: "trap_bar", role: "top", name: "Trap Bar · Top-Set", latest: 147, best: 147,
                                 lastDay: now, entries: 6, trend: .up),
            PerformanceForm.Lift(exerciseID: "bench", role: "top", name: "Bank · Top-Set", latest: 99, best: 102,
                                 lastDay: now, entries: 5, trend: .flat),
            PerformanceForm.Lift(exerciseID: "pullup", role: nil, name: "Klimmzug (Gesamtlast)", latest: 108, best: 116,
                                 lastDay: now, entries: 4, trend: .down),
        ]
        try render(screen(VStack(spacing: 12) { ForEach([DayFormLevel.ready, .normal, .easy, .rest], id: \.self) { DayFormCard(form: DayForm(level: $0, signals: $0 == .easy ? form.signals : [], points: 0)) }; DayFormCard(form: nil); StrengthDashboard(lifts: lifts) }, title: "", scheme: .light),
                   name: "workout-form")

        let symptoms = QuestionRow(question: QuestionCatalog.question("symptoms")!, answer: .constant(.list([1, 5])))
        try render(screen(symptoms, title: "", scheme: .light), name: "workout-symptoms")
    }

    /// Review renders (git-ignored): the main screens with the largest regular and an accessibility text size.
    @Test(.enabled(if: directory != nil), arguments: [DynamicTypeSize.xxxLarge, .accessibility2])
    func largeText(size: DynamicTypeSize) throws {
        let now = Calendar.current.date(bySettingHour: 17, minute: 15, second: 0, of: .now)!
        let today = LocalDay.logicalToday(now)
        let plan = PreviewData.plan(on: now)
        let session = plan.weeks[0].sessions[0]
        let logs = Dictionary(uniqueKeysWithValues: PreviewData.exerciseLogs(on: now).map { ($0.itemID, $0) })
        let daily = DailyCardContent(now: now, days: PreviewData.days(endingAt: now), workouts: PreviewData.workouts(on: now),
                                     entries: PreviewData.entries(endingAt: now), sessions: PreviewData.sessions(on: now), plan: plan,
                                     exerciseLogs: PreviewData.exerciseLogs(on: now), syncState: .idle, lastSync: now)
        let item = session.items[2]
        let training = VStack(spacing: Theme.m) {
            WorkoutHero(session: session, progress: SessionProgress(entered: 2, total: 6, requiredOpen: 3), workout: nil, start: {})
            ExerciseCard(item: item, exercise: plan.exercise(item.exercise), session: session, day: today, order: 0,
                         existing: logs[item.id], last: nil, readiness: nil, isExpanded: true, toggle: {}, setDone: { _, _ in })
            RestBar(end: Date.now.addingTimeInterval(84), total: 150, extend: { _ in }, skip: {})
            QuestionRow(question: QuestionCatalog.question("pain_knee_right_morning")!, answer: .constant(.int(4))).card()
        }
        try render(screen(daily, title: "", scheme: .light).environment(\.dynamicTypeSize, size), name: "workout-large-daily-\(size)")
        try render(screen(training, title: "", scheme: .light).environment(\.dynamicTypeSize, size), name: "workout-large-training-\(size)")
    }

    /// Large title plus content, the way the tab looks without the navigation bar.
    private func screen(_ content: some View, title: String, scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.largeTitle.bold())
                .padding(.top, 8)
            content
        }
        .padding(.horizontal, Theme.l)
        .padding(.vertical, Theme.m)
        .frame(width: 393)
        .background(Theme.screenBackground)
        .environment(\.colorScheme, scheme)
        .environment(\.locale, Locale(identifier: "de_DE"))
    }

    /// Answer controls of the morning check (the real sheet is a Form, which ImageRenderer cannot draw).
    @Test(.enabled(if: directory != nil))
    func morningCheckControls() throws {
        let answers: [String: AnswerValue] = [
            "sleep_quality": .int(5), "pain_knee_right_morning": .int(4),
            "caffeine_today": .bool(true), "last_caffeine_time": .time(15 * 60 + 30), "alcohol_drinks": .int(2),
        ]
        let ids = ["sleep_quality", "energy", "pain_knee_right_morning", "last_caffeine_time", "alcohol_drinks"]
        let questions = ids.compactMap(QuestionCatalog.question)
        let view = VStack(spacing: 12) {
            ForEach(questions) { question in
                QuestionRow(question: question, answer: .constant(answers[question.id]))
                    .card()
            }
        }
        .padding()
        .frame(width: 393)
        .background(Theme.screenBackground)
        .environment(\.locale, Locale(identifier: "de_DE"))

        try render(view, name: "check-in-controls")
    }

    /// Exercise cards of the training mode (collapsed, done, expanded) and the rest bar. For review only: text fields
    /// and timer progress bars cannot be rendered offscreen, so these files are git-ignored.
    @Test(.enabled(if: directory != nil), arguments: [ColorScheme.light, .dark])
    func workoutScreen(scheme: ColorScheme) throws {
        let now = Calendar.current.date(bySettingHour: 18, minute: 20, second: 0, of: .now)!
        let plan = PreviewData.plan(on: now)
        let session = plan.weeks[0].sessions[0]
        let logs = Dictionary(uniqueKeysWithValues: PreviewData.exerciseLogs(on: now).map { ($0.itemID, $0) })
        let expandedIDs: Set<String> = ["w17-a-3", "w17-a-4"]
        let view = VStack(spacing: 12) {
            WorkoutHero(session: session, progress: PlanEvaluation.progress(of: session, rows: logs.values.map(\.row)),
                        workout: ActiveWorkout(sessionID: session.id, unit: session.unit, title: session.title, day: now,
                                               startedAt: Date.now.addingTimeInterval(-24 * 60 - 13)),
                        start: {})
            ForEach(session.items.prefix(4)) { item in
                ExerciseCard(item: item, exercise: plan.exercise(item.exercise), session: session, day: LocalDay.logicalToday(now),
                             order: 0, existing: logs[item.id], last: nil, readiness: nil,
                             isExpanded: expandedIDs.contains(item.id), toggle: {}, setDone: { _, _ in })
            }
            RestBar(end: Date.now.addingTimeInterval(84), total: 150, extend: { _ in }, skip: {})
        }
        .padding(.horizontal, Theme.l)
        .padding(.vertical, Theme.m)
        .frame(width: 393)
        .background(Theme.screenBackground)
        .environment(\.colorScheme, scheme)
        .environment(\.locale, Locale(identifier: "de_DE"))

        try render(view, name: "workout-\(scheme == .dark ? "dark" : "light")")
    }

    private func render(_ view: some View, name: String) throws {
        let renderer = ImageRenderer(content: view.environment(\.isRenderedOffscreen, true))
        renderer.scale = 3
        let data = try #require(renderer.uiImage?.pngData())
        try data.write(to: URL(fileURLWithPath: Self.directory!).appendingPathComponent("\(name).png"))
    }
}
