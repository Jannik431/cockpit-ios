import Foundation
import Testing
@testable import Cockpit

/// All plan content here is synthetic.
struct PlanDocumentTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func day(_ text: String) -> Date { PlanDate.day(text, calendar: berlin)! }

    static let json = """
    {
      "schema_version": 1,
      "written_at": "2027-01-04T18:30:00+01:00",
      "unknown_field": "wird ignoriert",
      "phase": { "id": "p1", "title": "Aufbau", "from": "2027-01-04", "until": "2027-01-31" },
      "rules": [
        { "id": "schulter", "text": "Schulter ≥ 3: kein Überkopfdrücken.", "when": [{ "metric": "shoulder_morning", "min": 3 }] },
        { "id": "allgemein", "text": "Ohne Bedingung" }
      ],
      "exercises": [
        { "id": "trap_bar", "name": "Trap Bar", "category": "leg", "measure": "kg" },
        { "id": "split_squat", "name": "Split Squat", "category": "leg", "measure": "kg", "per_side": true },
        { "id": "wall_sit", "name": "Wall Sit", "category": "prehab", "measure": "s" },
        { "id": "plyo", "name": "Plyo", "category": "plyo", "measure": "contacts" }
      ],
      "weeks": [
        {
          "label": "W1", "start": "2027-01-04", "title": "Woche 1",
          "sessions": [
            { "id": "w1-a", "unit": "A", "title": "A", "planned_date": "2027-01-05", "priority": 1,
              "items": [
                { "id": "w1-a-1", "exercise": "trap_bar", "role": "top", "core": true, "sets": 2,
                  "reps": { "min": 3, "max": 5 }, "target": 102.5, "rir": { "min": 1, "max": 2 }, "rest_s": 180,
                  "progression": { "reps_top": 5, "rir_min": 1, "step_kg": 2.5 },
                  "requires": [{ "metric": "back_morning", "max": 2 }], "alternative": "Split Squat" },
                { "id": "w1-a-2", "exercise": "split_squat", "sets": 2, "reps": { "min": 6, "max": 10 }, "target": 40, "tempo": "3-1-1" },
                { "id": "w1-a-3", "exercise": "wall_sit", "sets": 4, "target": 45, "status": "dropped" }
              ] },
            { "id": "w1-c", "unit": "C", "title": "C", "priority": 2, "items": [] },
            { "id": "w1-spiel", "unit": "Spiel", "title": "Spiel", "planned_date": "2027-01-09" }
          ]
        }
      ]
    }
    """

    private var plan: PlanDocument { try! PlanDocument.decode(Data(Self.json.utf8)) }

    @Test func decodesSnakeCaseAndIgnoresUnknownFields() throws {
        let plan = try PlanDocument.decode(Data(Self.json.utf8))
        #expect(plan.schemaVersion == 1)
        #expect(plan.phase?.title == "Aufbau")
        #expect(plan.exercise("split_squat")?.perSide == true)
        let item = plan.weeks[0].sessions[0].items[0]
        #expect(item.restS == 180)
        #expect(item.progression == PlanProgression(repsTop: 5, rirMin: 1, stepKg: 2.5))
        #expect(item.isCore)
        #expect(plan.weeks[0].sessions[1].plannedDate == nil)
        #expect(plan.weeks[0].sessions[2].items.isEmpty)   // "items" missing
    }

    @Test func minimalPlanDecodes() throws {
        let plan = try PlanDocument.decode(Data(#"{"schema_version": 1}"#.utf8))
        #expect(plan.weeks.isEmpty && plan.rules.isEmpty && plan.exercises.isEmpty)
    }

    @Test func findsWeekAndSessionsOfADay() {
        #expect(plan.week(containing: day("2027-01-10"), calendar: berlin)?.label == "W1")
        #expect(plan.week(containing: day("2027-01-11"), calendar: berlin) == nil)
        #expect(plan.sessions(on: day("2027-01-05"), calendar: berlin).map(\.id) == ["w1-a"])
        #expect(plan.sessions(on: day("2027-01-06"), calendar: berlin).isEmpty)
        #expect(plan.lastDay(calendar: berlin) == day("2027-01-10"))
    }

    @Test func suggestsUnplannedUnitOfMatchingKind() {
        let tuesday = day("2027-01-05")
        #expect(PlanEvaluation.suggestedUnit(on: tuesday, kind: .gym, plan: plan, loggedUnits: [], calendar: berlin) == "A")
        #expect(PlanEvaluation.suggestedUnit(on: tuesday, kind: .gym, plan: plan, loggedUnits: ["A"], calendar: berlin) == nil)
        #expect(PlanEvaluation.suggestedUnit(on: tuesday, kind: .handball, plan: plan, loggedUnits: [], calendar: berlin) == nil)
        #expect(PlanEvaluation.suggestedUnit(on: day("2027-01-09"), kind: .handball, plan: plan, loggedUnits: [], calendar: berlin) == "Spiel")
        #expect(PlanEvaluation.suggestedUnit(on: tuesday, kind: nil, plan: plan, loggedUnits: [], calendar: berlin) == "A")
        #expect(PlanEvaluation.suggestedUnit(on: tuesday, kind: .gym, plan: nil, loggedUnits: [], calendar: berlin) == nil)
    }

    @Test func marksDatedAndFlexibleSessionsDone() {
        let week = plan.weeks[0]
        let logs: [(day: Date, unit: String)] = [(day("2027-01-05"), "A"), (day("2027-01-07"), "C"), (day("2027-01-12"), "Spiel")]
        #expect(PlanEvaluation.doneSessions(in: week, logs: logs, calendar: berlin) == ["w1-a", "w1-c"])
        // A logged on another day does not tick the dated A.
        #expect(PlanEvaluation.doneSessions(in: week, logs: [(day("2027-01-06"), "A")], calendar: berlin).isEmpty)
    }

    @Test func describesItemsInGerman() {
        let items = plan.weeks[0].sessions[0].items
        #expect(PlanFormat.detail(items[0], exercise: plan.exercise("trap_bar")) == "2 × 3–5 · 102,5 kg · RIR 1–2 · Pause 3 min")
        #expect(PlanFormat.detail(items[1], exercise: plan.exercise("split_squat")) == "2 × 6–10/Seite · 40 kg · Tempo 3-1-1")
        #expect(PlanFormat.detail(items[2], exercise: plan.exercise("wall_sit")) == "4 × 45 s")
        #expect(PlanFormat.condition(PlanCondition(metric: "back_morning", min: nil, max: 2)) == "Rücken morgens ≤ 2")
        #expect(PlanFormat.condition(PlanCondition(metric: "knee_light", min: nil, max: 0)) == "Knie-Ampel Grün")
    }
}

struct PlanEvaluationTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private var today: Date { PlanDate.day("2027-01-06", calendar: berlin)! }
    private func day(_ offset: Int) -> Date { berlin.date(byAdding: .day, value: offset, to: today)! }

    private func days(_ values: [Int: Int]) -> [Date: Int] {
        Dictionary(uniqueKeysWithValues: values.map { (day($0.key), $0.value) })
    }

    private func light(_ morning: [Int: Int], session: [Int: Int] = [:]) -> PainLight? {
        PainLight.knee(on: today, morning: days(morning), session: days(session), calendar: berlin)
    }

    private func shoulder(_ morning: [Int: Int], session: [Int: Int] = [:], throwing: [Int: Int] = [:]) -> PainLight? {
        PainLight.shoulder(on: today, morning: days(morning), session: days(session), throwVolume: days(throwing), calendar: berlin)
    }

    @Test func kneeLightFollowsThePlanRules() {
        #expect(light([:]) == nil)                              // no morning value today
        #expect(light([0: 2]) == .green)
        #expect(light([0: 3]) == .green)
        #expect(light([0: 4]) == .yellow)
        #expect(light([0: 6]) == .red)
        #expect(light([0: 2], session: [-1: 4]) == .yellow)   // under load yesterday
        #expect(light([0: 2], session: [-1: 3]) == .green)
        #expect(light([-2: 1, -1: 2, 0: 3]) == .yellow)       // rising two days to 3
        #expect(light([-2: 0, -1: 1, 0: 2]) == .green)        // rising, but below 3
        #expect(light([-2: 4, -1: 5, 0: 4]) == .red)          // three mornings ≥ 4 ≈ longer than 48 h
        #expect(light([-2: 3, -1: 5, 0: 4]) == .yellow)
    }

    @Test func shoulderLightFollowsTheDraftRules() {
        #expect(shoulder([:]) == nil)                                 // no morning value today
        #expect(shoulder([0: 0]) == .green)
        #expect(shoulder([0: 2]) == .green)
        #expect(shoulder([0: 3]) == .yellow)                          // plan rules start at 3
        #expect(shoulder([0: 5]) == .yellow)
        #expect(shoulder([0: 6]) == .red)
        #expect(shoulder([-2: 4, -1: 4, 0: 4]) == .red)              // three mornings ≥ 4
        #expect(shoulder([-2: 3, -1: 4, 0: 4]) == .yellow)
        #expect(shoulder([0: 1], session: [-1: 4]) == .yellow)        // pain under load yesterday
        #expect(shoulder([0: 1], session: [-1: 3]) == .green)
        #expect(shoulder([0: 2], throwing: [-1: 3]) == .yellow)       // much throwing yesterday and 2 this morning
        #expect(shoulder([0: 1], throwing: [-1: 3]) == .green)
        #expect(shoulder([0: 2], throwing: [-1: 2]) == .green)
        #expect(shoulder([0: 2], throwing: [-2: 3]) == .green)        // only yesterday counts
    }

    @Test func lightConditionsReadAsText() {
        #expect(PlanFormat.condition(PlanCondition(metric: "shoulder_light", min: nil, max: 0)) == "Schulter-Ampel Grün")
        #expect(PlanFormat.condition(PlanCondition(metric: "shoulder_light", min: 1, max: nil)) == "Schulter-Ampel Gelb oder Rot")
        #expect(PlanFormat.condition(PlanCondition(metric: "knee_light", min: nil, max: 1)) == "Knie-Ampel höchstens Gelb")
    }

    @Test func conditionsAreMetViolatedOrOpen() {
        var readiness = PlanReadiness()
        readiness.values[.backMorning] = 2
        let back = [PlanCondition(metric: "back_morning", min: nil, max: 2)]
        #expect(PlanEvaluation.state(of: back, readiness: readiness) == .met)
        readiness.values[.backMorning] = 3
        #expect(PlanEvaluation.state(of: back, readiness: readiness) == .violated)

        let shoulder = [PlanCondition(metric: "shoulder_morning", min: nil, max: 2)]
        #expect(PlanEvaluation.state(of: shoulder, readiness: PlanReadiness()) == .open)
        #expect(PlanEvaluation.state(of: shoulder + back, readiness: readiness) == .violated)
        #expect(PlanEvaluation.state(of: [PlanCondition(metric: "unbekannt", min: 1, max: nil)], readiness: readiness) == .met)
        #expect(PlanEvaluation.state(of: nil, readiness: readiness) == .met)
    }

    @Test func readinessCombinesMorningAndKneeLight() {
        let morning = [today: MorningPain(knee: 4, shoulder: 3, elbow: 1, back: 0, soreness: 2)]
        let readiness = PlanReadiness.make(on: today, morning: morning, sessionKnee: [:], calendar: berlin)
        #expect(readiness.values[.kneeMorning] == 4)
        #expect(readiness.values[.shoulderMorning] == 3)
        #expect(readiness.kneeLight == .yellow)
        #expect(readiness.shoulderLight == .yellow)

        let calm = [today: MorningPain(knee: 0, shoulder: 2)]
        let afterThrowing = PlanReadiness.make(on: today, morning: calm, sessionKnee: [:], throwVolume: [day(-1): 3], calendar: berlin)
        #expect(afterThrowing.shoulderLight == .yellow)
        #expect(afterThrowing.kneeLight == .green)
        let condition = [PlanCondition(metric: "shoulder_light", min: nil, max: 0)]
        #expect(PlanEvaluation.state(of: condition, readiness: afterThrowing) == .violated)

        let plan = try! PlanDocument.decode(Data(PlanDocumentTests.json.utf8))
        #expect(PlanEvaluation.activeRules(plan, readiness: readiness).map(\.id) == ["schulter"])
        #expect(PlanEvaluation.activeRules(plan, readiness: PlanReadiness()).isEmpty)
    }
}

struct AppExpiryTests {
    @Test func readsExpirationDateFromProfile() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>ExpirationDate</key><date>2027-01-10T14:05:00Z</date><key>Name</key><string>Test</string></dict></plist>
        """
        var data = Data([0x30, 0x82, 0x01, 0xFF, 0x00])   // signature bytes around the plist
        data.append(Data(plist.utf8))
        data.append(Data([0xA0, 0x00, 0x31]))
        #expect(AppExpiry.expirationDate(fromProfile: data) == ISO8601DateFormatter().date(from: "2027-01-10T14:05:00Z"))
        #expect(AppExpiry.expirationDate(fromProfile: Data("kein Profil".utf8)) == nil)
    }

    @Test func warnsWithinTwoDaysAndRemindsTheEveningBefore() {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let expiry = berlin.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 15, minute: 5))!
        let now = berlin.date(from: DateComponents(year: 2027, month: 1, day: 7, hour: 12))!

        #expect(!AppExpiry.needsWarning(expiresAt: expiry, now: now))
        #expect(AppExpiry.needsWarning(expiresAt: expiry, now: now.addingTimeInterval(2 * 86_400)))
        #expect(!AppExpiry.needsWarning(expiresAt: nil, now: now))

        let reminder = ReminderPlanner.expiryReminder(expiresAt: expiry, now: now, calendar: berlin)
        #expect(reminder?.date == berlin.date(from: DateComponents(year: 2027, month: 1, day: 9, hour: 19)))
        #expect(reminder?.route == ReminderRoute.expiry)
        let tooLate = berlin.date(from: DateComponents(year: 2027, month: 1, day: 9, hour: 20))!
        #expect(ReminderPlanner.expiryReminder(expiresAt: expiry, now: tooLate, calendar: berlin) == nil)
    }
}
