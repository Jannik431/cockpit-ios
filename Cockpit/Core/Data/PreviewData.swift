#if DEBUG
import Foundation

/// Synthetic, deterministic data for SwiftUI previews and screenshots. Not real health data.
enum PreviewData {
    static func days(endingAt now: Date, count: Int = 45, calendar: Calendar = .current) -> [DailyMetrics] {
        LocalDay.window(endingAt: now, count: count, calendar: calendar).enumerated().map { index, day in
            let i = Double(index)
            let isToday = index == count - 1
            let metrics = DailyMetrics(day: day, fetchedAt: now)

            // Two nights without data to show gaps.
            guard index != count - 12 && index != count - 11 else { return metrics }

            let sleep = isToday ? 412 : 452 + 28 * sin(i * 0.9) + (index % 7 == 5 ? -55 : 0)
            let inBedStart = calendar.date(byAdding: .minute, value: -(sleep.rounded() > 430 ? 85 : 55), to: day)!
            metrics.inBedStart = inBedStart
            metrics.inBedEnd = inBedStart.addingTimeInterval((sleep + 32) * 60)
            metrics.asleepMin = Int(sleep.rounded())
            metrics.deepMin = Int((sleep * 0.17).rounded())
            metrics.remMin = Int((sleep * 0.21).rounded())
            metrics.coreMin = Int(sleep.rounded()) - metrics.deepMin! - metrics.remMin!
            metrics.awakeMin = 24
            metrics.sleepSegmentsJSON = try? JSONEncoder().encode(segments(from: inBedStart, to: metrics.inBedEnd!))
            metrics.sleepSource = "com.example.tracker"

            let hrv = isToday ? 24.6 : 33 * exp(0.16 * sin(i * 1.3) + 0.05 * cos(i * 2.1))
            let samples = [0.92, 1.0, 1.08].enumerated().map { offset, factor in
                HRVSample(time: day.addingTimeInterval(Double(2 + offset * 2) * 3600), ms: hrv * factor)
            }
            metrics.hrvMetric = HRVMetric.id
            metrics.hrvSamplesJSON = try? JSONEncoder().encode(samples)
            metrics.hrvNightMeanMs = hrv
            metrics.hrvSource = "com.example.tracker"

            metrics.restingHR = isToday ? 61 : (58 + 2 * sin(i * 0.7)).rounded()
            metrics.restingHRSource = "com.example.tracker"
            return metrics
        }
    }

    /// Synthetic sleep cycles: deep sleep early in the night, longer REM phases towards the morning.
    static func segments(from start: Date, to end: Date) -> [SleepSegment] {
        var result: [SleepSegment] = []
        var time = start.addingTimeInterval(12 * 60)
        var cycle = 0
        while time < end.addingTimeInterval(-10 * 60) {
            let deep = max(40 - cycle * 10, 5)
            let rem = min(12 + cycle * 7, 38)
            let pattern: [(SleepStage, Int)] = [
                (.asleepCore, 22), (.asleepDeep, deep), (.asleepCore, 18), (.asleepREM, rem),
            ] + (cycle % 2 == 1 ? [(.awake, 4)] : [])
            for (stage, minutes) in pattern where time < end {
                let next = min(time.addingTimeInterval(Double(minutes) * 60), end)
                result.append(SleepSegment(start: time, end: next, stage: stage.rawValue))
                time = next
            }
            cycle += 1
        }
        return result
    }

    static func workouts(on now: Date, calendar: Calendar = .current) -> [HealthWorkout] {
        let day = LocalDay.start(of: now, calendar: calendar)
        let at: (Int, Int) -> Date = { hour, minute in
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }
        return [
            HealthWorkout(healthID: gymWorkoutID, day: day, start: at(12, 10), end: at(13, 15),
                          activityTypeRaw: 50, activityTypeName: "Krafttraining", sourceBundleID: "com.example.tracker"),
            HealthWorkout(healthID: UUID(), day: day, start: at(19, 0), end: at(19, 42),
                          activityTypeRaw: 3000, activityTypeName: "Andere", sourceBundleID: "com.example.tracker"),
            HealthWorkout(healthID: UUID(), day: day, start: at(19, 55), end: at(20, 35),
                          activityTypeRaw: 3000, activityTypeName: "Andere", sourceBundleID: "com.example.tracker"),
        ]
    }

    private static let gymWorkoutID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    /// The gym session already has an RPE; the handball session does not.
    static func sessions(on now: Date, calendar: Calendar = .current) -> [CompletedSession] {
        let gym = workouts(on: now, calendar: calendar)[0]
        let session = CompletedSession(day: gym.day, start: gym.start, end: gym.end, kind: .gym,
                                       durationMin: 65, workoutIDs: [gymWorkoutID])
        session.sessionRPE = 6
        session.planUnit = "B"
        return [session]
    }

    /// A synthetic plan whose week contains `now`, with a gym session today and a flexible one.
    static func plan(on now: Date, calendar: Calendar = .current) -> PlanDocument {
        var cal = calendar
        cal.firstWeekday = 2
        let today = LocalDay.start(of: now, calendar: calendar)
        let monday = cal.dateInterval(of: .weekOfYear, for: today)!.start
        let format: (Date) -> String = { date in
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        }
        let saturday = cal.date(byAdding: .day, value: 5, to: monday)!
        let json = """
        {
          "schema_version": 1,
          "written_at": "\(format(monday))T18:00:00+01:00",
          "phase": { "title": "Aufbau" },
          "rules": [
            { "id": "knie_gelb", "text": "Knie-Ampel Gelb: kein Plyo, Beinübungen −20 %.", "when": [{ "metric": "knee_light", "min": 1 }] }
          ],
          "exercises": [
            { "id": "warmup", "name": "Aufwärmen", "category": "prehab", "measure": "check" },
            { "id": "trap_bar", "name": "Trap Bar", "category": "leg", "measure": "kg" },
            { "id": "pullup", "name": "Klimmzug (Gesamtlast)", "category": "pull", "measure": "kg" },
            { "id": "split_squat", "name": "Split Squat", "category": "leg", "measure": "kg", "per_side": true },
            { "id": "plyo", "name": "Plyo-Block", "category": "plyo", "measure": "contacts" },
            { "id": "nordic", "name": "Nordic", "category": "leg", "measure": "reps" }
          ],
          "weeks": [
            {
              "label": "W17", "start": "\(format(monday))", "title": "Aufbau, Spiel am Samstag",
              "sessions": [
                { "id": "w17-a", "unit": "A", "title": "Beine schwer + Zug", "planned_date": "\(format(today))",
                  "priority": 1, "duration_min": 55,
                  "items": [
                    { "id": "w17-a-1", "exercise": "warmup", "core": true, "sets": 1, "note": "Tibialis, Band-Außenrotation, Spanish Squat" },
                    { "id": "w17-a-2", "exercise": "plyo", "core": true, "sets": 1, "target": 30,
                      "requires": [{ "metric": "knee_light", "max": 0 }], "alternative": "Knie nicht Grün: Plyo entfällt" },
                    { "id": "w17-a-3", "exercise": "trap_bar", "role": "top", "core": true, "sets": 2,
                      "reps": { "min": 3, "max": 5 }, "target": 120, "rir": { "min": 1, "max": 2 }, "rest_s": 180,
                      "requires": [{ "metric": "back_morning", "max": 2 }], "alternative": "Rücken > 2: Split Squat statt Trap Bar" },
                    { "id": "w17-a-4", "exercise": "pullup", "core": true, "sets": 3, "reps": { "min": 4, "max": 6 },
                      "target": 90, "rir": { "min": 2, "max": 3 }, "rest_s": 150, "superset": "a" },
                    { "id": "w17-a-5", "exercise": "split_squat", "core": true, "sets": 2, "reps": { "min": 6, "max": 10 },
                      "target": 40, "rir": { "min": 2, "max": 2 }, "tempo": "3-1-1", "superset": "a" },
                    { "id": "w17-a-6", "exercise": "nordic", "sets": 2, "reps": { "min": 3, "max": 5 }, "tempo": "3–5 s ablassen" }
                  ] },
                { "id": "w17-c", "unit": "C", "title": "Oberkörper moderat", "priority": 2, "items": [] },
                { "id": "w17-spiel", "unit": "Spiel", "title": "Spiel", "planned_date": "\(format(saturday))" }
              ]
            }
          ]
        }
        """
        return try! PlanDocument.decode(Data(json.utf8))
    }

    /// Two exercises of today's synthetic plan session already entered.
    static func exerciseLogs(on now: Date, calendar: Calendar = .current) -> [ExerciseLog] {
        let today = LocalDay.logicalToday(now, calendar: calendar)
        let warmup = ExerciseLog(day: today, planUnit: "A", sessionID: "w17-a", itemID: "w17-a-1", order: 0,
                                 exerciseID: "warmup", exerciseName: "Aufwärmen", measure: "check", status: .asPlanned)
        warmup.setsDone = 1
        let top = ExerciseLog(day: today, planUnit: "A", sessionID: "w17-a", itemID: "w17-a-3", order: 2,
                              exerciseID: "trap_bar", exerciseName: "Trap Bar", measure: "kg", status: .asPlanned)
        top.role = "top"
        top.value = 120
        top.reps = [5, 4]
        top.rirLastSet = 1
        top.setsDone = 2
        return [warmup, top]
    }

    /// Twelve weeks of logged sessions before today: gym Mon/Fri, handball Tue/Thu, match Sat.
    /// Load slowly builds up, with a lighter week every fourth week; a few sessions lack an RPE.
    static func history(endingAt now: Date, weeks: Int = 12, calendar: Calendar = .current) -> [CompletedSession] {
        let today = LocalDay.start(of: now, calendar: calendar)
        return (1...(weeks * 7)).compactMap { offset -> CompletedSession? in
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let weekday = calendar.component(.weekday, from: day)
            let week = Double(offset / 7)
            let deload = (offset / 7) % 4 == 2
            let plan: (SessionKind, Int, Int, String, Bool)? = switch weekday {
            case 2, 6: (.gym, 60, 6, weekday == 2 ? "A" : "B", false)
            case 3, 5: (.handball, 90, 6, "Handball", false)
            case 7: (.handball, 60, 8, "Spiel", true)
            default: nil
            }
            guard let (kind, minutes, rpe, unit, isMatch) = plan else { return nil }
            let start = calendar.date(bySettingHour: kind == .gym ? 17 : 19, minute: 0, second: 0, of: day)!
            let duration = Int(Double(minutes) * (deload ? 0.7 : 1) * (1 - week * 0.02))
            let session = CompletedSession(day: day, start: start, end: start.addingTimeInterval(Double(duration) * 60),
                                           kind: kind, durationMin: duration, workoutIDs: [])
            session.sessionRPE = offset % 17 == 4 ? nil : max(2, rpe - (deload ? 2 : 0) + (offset % 3 == 0 ? 1 : 0))
            session.planUnit = unit
            if kind == .handball {
                session.isMatch = isMatch
                session.throwVolume = isMatch ? 3 : (offset % 2 == 0 ? 1 : 2)
                session.kneePainLeft = 0
                session.kneePainRight = offset % 5 == 0 ? 4 : 2
            }
            return session
        }
    }

    /// Morning check-ins with Zepp RMSSD for the last weeks; today's morning is complete.
    static func entries(endingAt now: Date, count: Int = 25, calendar: Calendar = .current) -> [QuestionnaireEntry] {
        LocalDay.window(endingAt: now, count: count, calendar: calendar).enumerated().map { index, day in
            let i = Double(index)
            let isToday = index == count - 1
            let entry = QuestionnaireEntry(day: day, phase: .morning, now: now)
            var answers: [String: AnswerValue] = [
                "sleep_quality": .int(isToday ? 4 : 5),
                "energy": .int(isToday ? 4 : 5),
                "muscle_soreness_level": .int(3),
                "muscle_soreness_region": .list([0]),
                "stress_level": .int(3),
                "training_motivation": .int(6),
                "illness": .int(0),
                "pain_knee_left_morning": .int(0),
                "pain_knee_right_morning": .int(isToday ? 2 : index % 6 == 1 ? 3 : 1),
                "pain_shoulder_left_morning": .int(0),
                "pain_shoulder_right_morning": .int(0),
                "pain_back_morning": .int(0),
                "pain_elbow_morning": .int(0),
                "hrv_rmssd_zepp": .double(isToday ? 38 : (44 * exp(0.12 * sin(i * 1.1) + 0.06 * sin(i * 0.15))).rounded()),
            ]
            // Synthetic weigh-ins on the suggested days, slowly going down.
            if QuestionCatalog.weighInWeekdays.contains(calendar.component(.weekday, from: day)) {
                answers["body_weight"] = .double(((86.8 - i * 0.03 + 0.4 * sin(i * 1.7)) * 10).rounded() / 10)
            }
            entry.save(answers: answers, note: nil, now: now)
            return entry
        }
    }
}
#endif
