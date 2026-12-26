import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case today
    case training
    case history
}

/// Tab bar: today, training (plan and training mode), history (load, body values, strength).
/// Settings sit behind the gear on "Heute".
/// Also opens the form a tapped notification points to, from the top level, so it works on every tab.
struct RootView: View {
    private enum RouteSheet: Identifiable {
        case checkIn(CheckInPhase, Date)
        case session(SessionDraft)

        var id: String {
            switch self {
            case .checkIn(let phase, let day): "checkIn-\(phase.rawValue)-\(day.timeIntervalSince1970)"
            case .session(let draft): "session-\(draft.id)"
            }
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @State private var tab: AppTab = .today
    @State private var router = NotificationRouter.shared
    @State private var launcher = WorkoutLauncher()
    @State private var routeSheet: RouteSheet?
    @Query(sort: \HealthWorkout.start) private var workouts: [HealthWorkout]
    @Query(sort: \CompletedSession.start) private var sessions: [CompletedSession]

    var body: some View {
        TabView(selection: $tab) {
            DashboardView(openTab: { tab = $0 }, launcher: launcher)
                .tabItem { Label("Heute", systemImage: "sun.max") }
                .tag(AppTab.today)

            TrainingView(launcher: launcher)
                .tabItem { Label("Training", systemImage: "dumbbell") }
                .tag(AppTab.training)

            HistoryView()
                .tabItem { Label("Verlauf", systemImage: "chart.xyaxis.line") }
                .tag(AppTab.history)
        }
        .modifier(WorkoutHost(launcher: launcher))
        .sheet(item: $routeSheet) { sheet in
            switch sheet {
            case .checkIn(let phase, let day): CheckInView(phase: phase, day: day)
            case .session(let draft): SessionLogView(draft: draft)
            }
        }
        .onAppear {
            DiagnosticsLog.shared.add("App sichtbar, Status \(phaseName)")
            handlePendingRoute()
        }
        .onChange(of: router.pendingRoute) { handlePendingRoute() }
        .onChange(of: scenePhase) { handlePendingRoute() }
        .onChange(of: routeSheet == nil) { _, closed in
            // A form saved from a notification changes reminders and the export.
            guard closed else { return }
            ExportService.shared.exportIfLinked(context: context)
            Task { await ReminderCenter.shared.refresh(context: context, inForeground: true) }
        }
    }

    private var phaseName: String {
        switch scenePhase {
        case .active: "aktiv"
        case .inactive: "inaktiv"
        case .background: "Hintergrund"
        @unknown default: "unbekannt"
        }
    }

    /// Waits until the app is really active: sheets presented while the app is launching or
    /// coming back from the background are dropped by iOS.
    private func handlePendingRoute() {
        guard let route = router.pendingRoute else { return }
        guard scenePhase == .active else {
            DiagnosticsLog.shared.add("Ziel \(route) wartet, App ist \(phaseName)")
            return
        }
        router.pendingRoute = nil
        tab = .today
        Task { @MainActor in
            if routeSheet != nil {
                routeSheet = nil
                try? await Task.sleep(for: .milliseconds(500))
            } else {
                try? await Task.sleep(for: .milliseconds(350))
            }
            open(route)
        }
    }

    private func open(_ route: String) {
        let now = Date.now
        let today = LocalDay.logicalToday(now)
        switch route {
        case ReminderRoute.morning, ReminderRoute.weighIn:
            routeSheet = .checkIn(.morning, today)
        case ReminderRoute.midday:
            routeSheet = .checkIn(.midday, today)
        case ReminderRoute.evening, ReminderRoute.symptoms:
            routeSheet = .checkIn(.evening, today)
        case ReminderRoute.expiry:
            // Opening the app is enough; the daily card shows the warning.
            break
        default:
            guard route.hasPrefix(ReminderRoute.sessionPrefix) else {
                DiagnosticsLog.shared.add("Unbekanntes Ziel \(route)")
                return
            }
            let key = String(route.dropFirst(ReminderRoute.sessionPrefix.count))
            let recent = workouts.filter { $0.end >= now.addingTimeInterval(-36 * 3600) && !$0.isHidden }
            guard let session = WorkoutGrouping.sessions(from: recent.map(\.info))
                .first(where: { $0.workoutIDs.map(\.uuidString).contains(key) }) else {
                DiagnosticsLog.shared.add("Einheit zu \(route) nicht gefunden")
                return
            }
            let log = sessions.first { $0.matches(session) }
            routeSheet = .session(SessionDraft(day: LocalDay.start(of: session.start), suggested: session, existing: log))
        }
        DiagnosticsLog.shared.add("Bogen geöffnet für \(route)")
    }
}
