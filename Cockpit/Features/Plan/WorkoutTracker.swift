import Foundation
import Observation
import UserNotifications

/// A training that has been started and not finished yet. Several can exist (e.g. a session split over two
/// visits); at most one is running, the others are paused and keep their time.
nonisolated struct ActiveWorkout: Codable, Equatable, Sendable, Identifiable {
    var sessionID: String
    var unit: String
    var title: String
    /// Day the entries are filed under.
    var day: Date
    /// First start, for the session log.
    var startedAt: Date
    /// Time of earlier running stretches.
    var accumulated: TimeInterval = 0
    /// Start of the current running stretch; `nil` = paused.
    var runningSince: Date?
    var restEndsAt: Date?
    var restSeconds: Int?

    var id: String { sessionID }
    var isRunning: Bool { runningSince != nil }

    func elapsed(at now: Date = .now) -> TimeInterval {
        accumulated + (runningSince.map { now.timeIntervalSince($0) } ?? 0)
    }

    /// A start date for `Text(_, style: .timer)` that shows the elapsed time including earlier stretches.
    var timerStart: Date? { runningSince?.addingTimeInterval(-accumulated) }

    init(sessionID: String, unit: String, title: String, day: Date, startedAt: Date) {
        self.sessionID = sessionID
        self.unit = unit
        self.title = title
        self.day = day
        self.startedAt = startedAt
        self.runningSince = startedAt
    }

    // Stored trainings from before pausing existed were always running.
    private enum CodingKeys: String, CodingKey {
        case sessionID, unit, title, day, startedAt, accumulated, runningSince, restEndsAt, restSeconds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(String.self, forKey: .sessionID)
        unit = try container.decode(String.self, forKey: .unit)
        title = try container.decode(String.self, forKey: .title)
        day = try container.decode(Date.self, forKey: .day)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        accumulated = try container.decodeIfPresent(TimeInterval.self, forKey: .accumulated) ?? 0
        if container.contains(.accumulated) {
            runningSince = try container.decodeIfPresent(Date.self, forKey: .runningSince)
        } else {
            runningSince = startedAt
        }
        restEndsAt = try container.decodeIfPresent(Date.self, forKey: .restEndsAt)
        restSeconds = try container.decodeIfPresent(Int.self, forKey: .restSeconds)
    }
}

/// A finished training, kept for a few days so the summary can add up all trainings of a day.
nonisolated struct FinishedTraining: Codable, Equatable, Sendable {
    let sessionID: String
    let day: Date
    let elapsed: TimeInterval
}

/// Training and rest timers. The rest end is also scheduled as a local notification, so it arrives with the
/// screen locked; the app itself only shows the countdown.
///
/// Every change works on a copy and assigns it back in one step (`update`), so no access to `workouts`
/// overlaps with another one (an overlapping access ends the app with an exclusivity violation).
@Observable
final class WorkoutTracker {
    static let shared = WorkoutTracker()
    static let restNotificationID = "cockpit.rest"
    static let defaultRest = 90

    private(set) var workouts: [ActiveWorkout] = [] {
        didSet { persist() }
    }
    private(set) var finished: [FinishedTraining] = [] {
        didSet { persistFinished() }
    }
    /// Finished trainings older than this are dropped.
    static let finishedKeepDays = 14

    @ObservationIgnored private let storageKey: String
    @ObservationIgnored private let legacyKey = "workout.active"
    @ObservationIgnored private var nextName: String?

    /// `storageKey` only differs in tests.
    init(storageKey: String = "workout.list") {
        self.storageKey = storageKey
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: storageKey + ".finished"),
           let stored = try? JSONDecoder().decode([FinishedTraining].self, from: data) {
            finished = stored
        }
        if let data = defaults.data(forKey: storageKey), let stored = try? JSONDecoder().decode([ActiveWorkout].self, from: data) {
            workouts = stored
        } else if let data = defaults.data(forKey: legacyKey), let single = try? JSONDecoder().decode(ActiveWorkout.self, from: data) {
            workouts = [single]
            defaults.removeObject(forKey: legacyKey)
        }
    }

    /// The running training, if any.
    var running: ActiveWorkout? { workouts.first(where: \.isRunning) }

    func workout(for sessionID: String) -> ActiveWorkout? { workouts.first { $0.sessionID == sessionID } }

    /// Active time of all trainings filed under `day`: finished ones plus those still open.
    func trainingTime(on day: Date, now: Date = .now) -> TimeInterval {
        finished.filter { $0.day == day }.reduce(0) { $0 + $1.elapsed }
            + workouts.filter { $0.day == day }.reduce(0) { $0 + $1.elapsed(at: now) }
    }

    /// Starts or resumes the training of `session`; a running training of another session is paused.
    func start(_ session: PlanSession, day: Date, now: Date = .now) {
        if workout(for: session.id)?.isRunning == true { return }
        var list = workouts.map { $0.sessionID == session.id ? $0 : Self.paused($0, at: now) }
        if let index = list.firstIndex(where: { $0.sessionID == session.id }) {
            list[index].runningSince = now
        } else {
            list.append(ActiveWorkout(sessionID: session.id, unit: session.unit, title: session.title, day: day, startedAt: now))
        }
        cancelRestNotification()
        workouts = list
    }

    func pause(_ sessionID: String, now: Date = .now) {
        guard workout(for: sessionID)?.isRunning == true else { return }
        cancelRestNotification()
        update(sessionID) { $0 = Self.paused($0, at: now) }
    }

    func startRest(_ sessionID: String, seconds: Int, next: String?, now: Date = .now) {
        guard workout(for: sessionID)?.isRunning == true else { return }
        let end = now.addingTimeInterval(Double(seconds))
        update(sessionID) {
            $0.restEndsAt = end
            $0.restSeconds = seconds
        }
        if let next { nextName = next }
        scheduleRestNotification(at: end)
    }

    func extendRest(_ sessionID: String, by seconds: Int, now: Date = .now) {
        guard let current = workout(for: sessionID), let end = current.restEndsAt else { return }
        let newEnd = max(end, now).addingTimeInterval(Double(seconds))
        guard newEnd > now.addingTimeInterval(1) else { return skipRest(sessionID) }
        let total = max((current.restSeconds ?? 0) + seconds, Int(newEnd.timeIntervalSince(now).rounded(.up)))
        update(sessionID) {
            $0.restEndsAt = newEnd
            $0.restSeconds = total
        }
        scheduleRestNotification(at: newEnd)
    }

    func skipRest(_ sessionID: String) {
        cancelRestNotification()
        update(sessionID) {
            $0.restEndsAt = nil
            $0.restSeconds = nil
        }
    }

    /// Clears a rest that has run out (the countdown disappears).
    func restEnded(_ sessionID: String, at end: Date) {
        guard workout(for: sessionID)?.restEndsAt == end else { return }
        update(sessionID) {
            $0.restEndsAt = nil
            $0.restSeconds = nil
        }
    }

    /// Ends the training of `sessionID`; returns it with its final time for the summary.
    @discardableResult
    func finish(_ sessionID: String, now: Date = .now) -> ActiveWorkout? {
        guard let current = workout(for: sessionID) else { return nil }
        if current.isRunning { cancelRestNotification() }
        let result = Self.paused(current, at: now)
        let cutoff = now.addingTimeInterval(-Double(Self.finishedKeepDays) * 86_400)
        finished = finished.filter { $0.day >= cutoff }
            + [FinishedTraining(sessionID: sessionID, day: result.day, elapsed: result.accumulated)]
        workouts = workouts.filter { $0.sessionID != sessionID }
        return result
    }

    // MARK: - Private

    private static func paused(_ workout: ActiveWorkout, at now: Date) -> ActiveWorkout {
        guard let since = workout.runningSince else { return workout }
        var copy = workout
        copy.accumulated += now.timeIntervalSince(since)
        copy.runningSince = nil
        copy.restEndsAt = nil
        copy.restSeconds = nil
        return copy
    }

    private func update(_ sessionID: String, _ change: (inout ActiveWorkout) -> Void) {
        var list = workouts
        guard let index = list.firstIndex(where: { $0.sessionID == sessionID }) else { return }
        change(&list[index])
        workouts = list
    }

    private func persist() {
        let list = workouts
        if list.isEmpty {
            UserDefaults.standard.removeObject(forKey: storageKey)
        } else if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func persistFinished() {
        if let data = try? JSONEncoder().encode(finished) {
            UserDefaults.standard.set(data, forKey: storageKey + ".finished")
        }
    }

    /// Replaces the pending rest notification (same identifier) with one at `end`.
    private func scheduleRestNotification(at end: Date) {
        let interval = end.timeIntervalSinceNow
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationID])
        guard interval > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Pause vorbei"
        content.body = nextName.map { "Weiter mit \($0)" } ?? "Nächster Satz"
        content.sound = .default
        let request = UNNotificationRequest(identifier: Self.restNotificationID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
        center.add(request)
    }

    private func cancelRestNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.restNotificationID])
    }
}
