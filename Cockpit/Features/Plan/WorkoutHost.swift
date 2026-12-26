import SwiftData
import SwiftUI

/// Opens the training mode from any tab.
@Observable
final class WorkoutLauncher {
    struct Target: Identifiable {
        let session: PlanSession
        let day: Date
        var id: String { session.id }
    }

    var target: Target?

    /// A started training of this session keeps its day (e.g. after midnight or when continued later).
    func open(_ session: PlanSession, day: Date) {
        target = Target(session: session, day: WorkoutTracker.shared.workout(for: session.id)?.day ?? day)
    }

    func resume(_ training: ActiveWorkout, plan: PlanDocument?) {
        if let session = plan?.weeks.flatMap(\.sessions).first(where: { $0.id == training.sessionID }) {
            target = Target(session: session, day: training.day)
        } else {
            // The plan was replaced: end the training, its entries are saved already.
            WorkoutTracker.shared.finish(training.sessionID)
        }
    }
}

/// Presents the training mode, afterwards the summary, and from there the form for the session load.
struct WorkoutHost: ViewModifier {
    @Bindable var launcher: WorkoutLauncher

    private enum FollowUp: Identifiable {
        case summary(WorkoutSummary)
        case load(SessionDraft)

        var id: String {
            switch self {
            case .summary(let summary): "summary-\(summary.id)"
            case .load(let draft): "load-\(draft.id)"
            }
        }
    }

    @Environment(\.modelContext) private var context
    @State private var planStore = PlanStore.shared
    @State private var tracker = WorkoutTracker.shared
    /// Shown once the training screen is closed.
    @State private var finishedSummary: WorkoutSummary?
    @State private var followUp: FollowUp?
    @Query(sort: \HealthWorkout.start) private var workouts: [HealthWorkout]
    @Query(sort: \QuestionnaireEntry.day, order: .reverse) private var entries: [QuestionnaireEntry]
    @Query(sort: \CompletedSession.start) private var sessions: [CompletedSession]
    @Query private var exerciseLogs: [ExerciseLog]

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $launcher.target, onDismiss: showSummary) { target in
                if let plan = planStore.currentDocument {
                    WorkoutView(session: target.session, plan: plan, day: target.day,
                                readiness: TrainingData.planReadiness(on: target.day, entries: entries, sessions: sessions),
                                onFinish: { finished in
                                    prepareSummary(session: target.session, plan: plan, day: target.day, workout: finished)
                                })
                }
            }
            .sheet(item: $followUp, onDismiss: afterChange) { item in
                switch item {
                case .summary(let summary): WorkoutSummaryView(summary: summary, enterLoad: { enterLoad(for: summary) })
                case .load(let draft): SessionLogView(draft: draft)
                }
            }
    }

    private func prepareSummary(session: PlanSession, plan: PlanDocument, day: Date, workout finished: ActiveWorkout?) {
        let rows = exerciseLogs.map(\.row)
        let day = finished?.day ?? day
        // Nothing entered that day and the timer never ran: nothing to sum up.
        guard finished != nil || rows.contains(where: { $0.day == day }) else { return }
        let end = Date.now
        let coveredByWatch = finished.map { training in
            workouts.contains { $0.start < end && $0.end > training.startedAt }
        } ?? true
        let total = tracker.trainingTime(on: day, now: end)
        finishedSummary = WorkoutSummary.make(session: session, plan: plan, rows: rows, day: day, workout: finished,
                                              totalDuration: total > 0 ? total : nil, coveredByWatch: coveredByWatch)
    }

    private func showSummary() {
        guard let summary = finishedSummary else { return }
        finishedSummary = nil
        followUp = .summary(summary)
    }

    /// Session log with the training's start and active time (pauses between visits excluded).
    private func enterLoad(for summary: WorkoutSummary) {
        guard let start = summary.startedAt else { return }
        let minutes = max(5, Int(((summary.sessionDuration ?? 0) / 60).rounded()))
        followUp = .load(SessionDraft(day: summary.day,
                                      manual: ManualSession(start: start, durationMin: minutes, planUnit: summary.unit)))
    }

    /// A saved session changes reminders and the export.
    private func afterChange() {
        ExportService.shared.exportIfLinked(context: context)
        Task { await ReminderCenter.shared.refresh(context: context, inForeground: true) }
    }
}
