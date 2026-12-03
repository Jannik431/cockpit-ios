import Foundation
import Observation
import OSLog
import UserNotifications

nonisolated let notificationLog = Logger(subsystem: "de.jannikpasch.cockpit", category: "notifications")

/// Receives notification taps and answer buttons and hands them to the app (see `ReminderRoute`).
@Observable
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    /// Set when a notification was tapped; `RootView` opens the matching form and clears it.
    var pendingRoute: String?

    /// Must run before the app finishes launching, otherwise the tap that launched the app is lost.
    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    // The completion-handler variants are used on purpose: with the `async` variants the system's completion
    // handler can end up being called off the main thread, which can crash the app right when a notification
    // is tapped. Here the handler is always called on the main thread, after the tap has been handled.

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let route = response.notification.request.content.userInfo["route"] as? String
        let delivered = response.notification.date
        let completion = MainThreadCompletion(completionHandler)

        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                NotificationRouter.shared.handle(action: action, route: route, deliveredAt: delivered)
            }
            completion.call()
        }
    }

    private func handle(action: String, route: String?, deliveredAt delivered: Date) {
        DiagnosticsLog.shared.add("Benachrichtigung angetippt: \(route ?? "ohne Ziel"), Aktion \(action)")
        if action.hasPrefix("energy."), let value = Int(action.dropFirst("energy.".count)) {
            Self.saveMiddayEnergy(value, deliveredAt: delivered)
        } else if action.hasPrefix("symptoms."), let index = Int(action.dropFirst("symptoms.".count)) {
            Self.saveSymptomTiming(index, deliveredAt: delivered)
        } else if action == UNNotificationDefaultActionIdentifier {
            pendingRoute = route
        }
    }

    /// Symptom timing from the evening notification. Later answers replace earlier ones; only the last one counts.
    private static func saveSymptomTiming(_ index: Int, deliveredAt date: Date) {
        guard QuestionCatalog.symptomTimes.indices.contains(index) else { return }
        let context = Persistence.container.mainContext
        QuestionnaireEntry.setAnswer(.int(index), for: "symptoms_time_of_day", phase: .evening,
                                     day: LocalDay.logicalToday(date), context: context)
        DiagnosticsLog.shared.add("Symptome aus der Benachrichtigung gespeichert: \(QuestionCatalog.symptomTimes[index])")
        ExportService.shared.exportIfLinked(context: context)
        Task { await ReminderCenter.shared.refresh(context: context, inForeground: false) }
    }

    /// Answer from the notification button, stored for the day the notification was shown.
    private static func saveMiddayEnergy(_ value: Int, deliveredAt date: Date) {
        let context = Persistence.container.mainContext
        QuestionnaireEntry.setAnswer(.int(value), for: "energy_midday", phase: .midday,
                                     day: LocalDay.logicalToday(date), context: context)
        DiagnosticsLog.shared.add("Energie am Mittag aus der Benachrichtigung gespeichert: \(value)")
        ExportService.shared.exportIfLinked(context: context)
        Task { await ReminderCenter.shared.refresh(context: context, inForeground: false) }
    }

    /// For checking taps: a notification for the morning check in a few seconds.
    func sendTestNotification(in seconds: TimeInterval = 5) async {
        let content = UNMutableNotificationContent()
        content.title = "Test: Morgen-Check"
        content.body = "Antippen sollte den Morgen-Check öffnen."
        content.sound = .default
        content.userInfo = ["route": ReminderRoute.morning]
        let request = UNNotificationRequest(identifier: "cockpit.test", content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
        do {
            try await UNUserNotificationCenter.current().add(request)
            DiagnosticsLog.shared.add("Test-Benachrichtigung geplant (in \(Int(seconds)) s)")
        } catch {
            DiagnosticsLog.shared.add("Test-Benachrichtigung fehlgeschlagen: \(error.localizedDescription)")
        }
    }
}

/// Carries the system's completion handler to the main queue. It is only ever called there, exactly once.
nonisolated private struct MainThreadCompletion: @unchecked Sendable {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    func call() {
        handler()
    }
}
