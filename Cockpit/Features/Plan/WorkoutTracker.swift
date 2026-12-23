import Foundation
import Observation
import UserNotifications

/// A training in progress. Kept in UserDefaults, so the timers survive closing the app.
nonisolated struct ActiveWorkout: Codable, Equatable, Sendable {
    var sessionID: String
    var unit: String
    var title: String
    /// Day the entries are filed under.
    var day: Date
    var startedAt: Date
    var restEndsAt: Date?
    var restSeconds: Int?
}

/// Training and rest timer. The rest end is also scheduled as a local notification, so it arrives with the
/// screen locked; the app itself only shows the countdown.
@Observable
final class WorkoutTracker {
    static let shared = WorkoutTracker()
    static let restNotificationID = "cockpit.rest"
    static let defaultRest = 90

    private(set) var active: ActiveWorkout? {
        didSet { persist() }
    }

    @ObservationIgnored private let storageKey = "workout.active"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey) {
            active = try? JSONDecoder().decode(ActiveWorkout.self, from: data)
        }
    }

    func isActive(_ session: PlanSession) -> Bool { active?.sessionID == session.id }

    /// Starts the training timer; a running training of another session is replaced.
    func start(_ session: PlanSession, day: Date, now: Date = .now) {
        guard active?.sessionID != session.id else { return }
        cancelRestNotification()
        active = ActiveWorkout(sessionID: session.id, unit: session.unit, title: session.title, day: day, startedAt: now)
    }

    func startRest(seconds: Int, next: String?, now: Date = .now) {
        guard active != nil else { return }
        active?.restEndsAt = now.addingTimeInterval(Double(seconds))
        active?.restSeconds = seconds
        scheduleRestNotification(next: next)
    }

    func extendRest(by seconds: Int, now: Date = .now) {
        guard let end = active?.restEndsAt else { return }
        let newEnd = max(end, now).addingTimeInterval(Double(seconds))
        guard newEnd > now else { return skipRest() }
        active?.restEndsAt = newEnd
        active?.restSeconds = (active?.restSeconds ?? 0) + seconds
        scheduleRestNotification(next: nil)
    }

    func skipRest() {
        active?.restEndsAt = nil
        active?.restSeconds = nil
        cancelRestNotification()
    }

    /// Clears a rest that has run out (the countdown disappears).
    func restEnded(at end: Date) {
        guard active?.restEndsAt == end else { return }
        active?.restEndsAt = nil
        active?.restSeconds = nil
    }

    /// Stops the training; returns it for the RPE prompt.
    @discardableResult
    func finish() -> ActiveWorkout? {
        let finished = active
        cancelRestNotification()
        active = nil
        return finished
    }

    // MARK: - Private

    private func persist() {
        if let active, let data = try? JSONEncoder().encode(active) {
            UserDefaults.standard.set(data, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }

    @ObservationIgnored private var nextName: String?

    private func scheduleRestNotification(next: String?) {
        if let next { nextName = next }
        guard let end = active?.restEndsAt else { return }
        let interval = end.timeIntervalSinceNow
        guard interval > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Pause vorbei"
        content.body = nextName.map { "Weiter mit \($0)" } ?? "Nächster Satz"
        content.sound = .default
        let request = UNNotificationRequest(identifier: Self.restNotificationID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationID])
        center.add(request)
    }

    private func cancelRestNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.restNotificationID])
    }
}
