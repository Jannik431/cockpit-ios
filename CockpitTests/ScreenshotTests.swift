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
        let view = DailyCardContent(
            now: now,
            days: PreviewData.days(endingAt: now),
            workouts: PreviewData.workouts(on: now),
            entries: PreviewData.entries(endingAt: now),
            sessions: PreviewData.sessions(on: now),
            plan: PreviewData.plan(on: now),
            exerciseLogs: PreviewData.exerciseLogs(on: now),
            syncState: .idle,
            lastSync: Calendar.current.date(bySettingHour: 7, minute: 42, second: 0, of: now),
            openWorkout: { _ in }
        )
        .padding(.horizontal)
        .padding(.vertical, 12)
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
        try render(screen(view, title: "Belastung", scheme: scheme), name: "load-\(scheme == .dark ? "dark" : "light")")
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
        try render(screen(view, title: "Trends", scheme: scheme), name: "trends-\(scheme == .dark ? "dark" : "light")")
    }

    /// Large title plus content, the way the tab looks without the navigation bar.
    private func screen(_ content: some View, title: String, scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.largeTitle.bold())
                .padding(.top, 8)
            content
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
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

    private func render(_ view: some View, name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let data = try #require(renderer.uiImage?.pngData())
        try data.write(to: URL(fileURLWithPath: Self.directory!).appendingPathComponent("\(name).png"))
    }
}
