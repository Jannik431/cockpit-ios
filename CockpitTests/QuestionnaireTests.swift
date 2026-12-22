import Foundation
import SwiftData
import Testing
@testable import Cockpit

struct QuestionCatalogTests {
    @Test func idsAreUnique() {
        let ids = QuestionCatalog.questions.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func painRegionsMorningAndEvening() {
        for region in QuestionCatalog.painRegions {
            #expect(QuestionCatalog.question("pain_\(region.id)_morning")?.kind == .pain)
        }
        // Evening: knee in everyday life instead of the v1 evening knee; other regions as before.
        #expect(QuestionCatalog.question("knee_daily_left")?.phase == .evening)
        #expect(QuestionCatalog.question("knee_daily_right")?.phase == .evening)
        #expect(QuestionCatalog.question("pain_knee_left_evening") == nil)
        #expect(QuestionCatalog.question("pain_shoulder_left_evening")?.kind == .pain)
    }

    @Test func retiredIDsAreNotReused() {
        let ids = Set(QuestionCatalog.questions.map(\.id))
        #expect(ids.isDisjoint(with: QuestionCatalog.retiredIDs))
    }

    @Test func conditionsPointToMatchingParentsOfTheSamePhase() {
        for question in QuestionCatalog.questions {
            guard let condition = question.shownIf else { continue }
            let parent = QuestionCatalog.question(condition.parentID)
            #expect(parent?.phase == question.phase)
            switch condition {
            case .yes: #expect(parent?.kind == .yesNo)
            case .choiceNot:
                guard case .choice = parent?.kind else {
                    Issue.record("\(question.id) depends on a non-choice question")
                    continue
                }
            case .countAbove:
                switch parent?.kind {
                case .count, .scale: break
                default: Issue.record("\(question.id) depends on a non-numeric question")
                }
            }
        }
    }

    @Test func symptomsOnlyWhenIllAndKeptOtherwiseDropped() {
        let symptoms = QuestionCatalog.question("symptoms")!
        #expect(!QuestionCatalog.isVisible(symptoms, answers: [:]))
        #expect(!QuestionCatalog.isVisible(symptoms, answers: ["illness": .int(0)]))
        #expect(QuestionCatalog.isVisible(symptoms, answers: ["illness": .int(1)]))

        let cleaned = QuestionCatalog.cleaned(["illness": .int(0), "symptoms": .list([0, 2])], phase: .morning)
        #expect(cleaned["symptoms"] == nil)
    }

    @Test func stressAndSorenessFromOlderVersionsAreTakenOverUnchanged() {
        let upgraded = QuestionCatalog.upgraded(["stress": .int(1), "muscle_soreness": .int(6), "energy": .int(4)])
        #expect(upgraded["stress_level"] == .int(1))
        #expect(upgraded["muscle_soreness_level"] == .int(6))
        #expect(upgraded["stress"] == .int(1))
    }

    @Test func wronglyTurnedAroundValueIsRepairedButManualChangeKept() {
        // An earlier version stored 8 − old when an old entry was re-saved: 1 became 7.
        #expect(QuestionCatalog.upgraded(["stress": .int(1), "stress_level": .int(7)])["stress_level"] == .int(1))
        // Changed by hand to something else: keep it.
        #expect(QuestionCatalog.upgraded(["stress": .int(1), "stress_level": .int(3)])["stress_level"] == .int(3))
        // Middle value: both readings agree.
        #expect(QuestionCatalog.upgraded(["stress": .int(4), "stress_level": .int(4)])["stress_level"] == .int(4))
    }

    @Test func answersOfOlderVersionsAreKeptWhenSaving() {
        let cleaned = QuestionCatalog.cleaned(["pain_knee_left_evening": .int(3), "alcohol_drinks": .int(0)], phase: .evening)
        #expect(cleaned["pain_knee_left_evening"] == .int(3))
    }

    @Test func followUpIsHiddenAndDroppedWhenNoCaffeine() {
        var answers: [String: AnswerValue] = ["caffeine_drinks": .int(2), "last_caffeine_time": .time(15 * 60)]
        let followUp = QuestionCatalog.question("last_caffeine_time")!
        #expect(QuestionCatalog.isVisible(followUp, answers: answers))

        answers["caffeine_drinks"] = .int(0)
        #expect(!QuestionCatalog.isVisible(followUp, answers: answers))
        #expect(QuestionCatalog.cleaned(answers, phase: .evening)["last_caffeine_time"] == nil)
    }

    @Test func redFlagTypesOnlyAfterYes() {
        let types = QuestionCatalog.question("knee_red_flag_types")!
        #expect(!QuestionCatalog.isVisible(types, answers: ["knee_red_flag": .bool(false)]))
        #expect(QuestionCatalog.isVisible(types, answers: ["knee_red_flag": .bool(true)]))
        #expect(QuestionCatalog.redFlags.count == QuestionCatalog.redFlagExportKeys.count)
    }

    @Test func optionalQuestionsDoNotBlockCompletion() {
        var answers: [String: AnswerValue] = [:]
        for question in QuestionCatalog.questions(for: .morning) where !question.optional {
            answers[question.id] = .int(3)
        }
        #expect(QuestionCatalog.missing(answers, phase: .morning).isEmpty)
        #expect(answers["hrv_rmssd_zepp"] == nil)
    }

    @Test func caffeineTimeIsOnlyRequiredWithDrinks() {
        var answers: [String: AnswerValue] = [
            "food_amount": .int(1), "protein_ok": .bool(true), "caffeine_drinks": .int(0), "alcohol_drinks": .int(0),
            "knee_red_flag": .bool(false), "symptoms_time_of_day": .int(0), "long_static_posture": .bool(false),
        ]
        for question in QuestionCatalog.questions(for: .evening) where question.kind == .pain {
            answers[question.id] = .int(0)
        }
        #expect(QuestionCatalog.missing(answers, phase: .evening).isEmpty)
        answers["caffeine_drinks"] = .int(3)
        #expect(QuestionCatalog.missing(answers, phase: .evening).map(\.id) == ["last_caffeine_time"])
    }
}

struct AnswerValueTests {
    @Test func encodesAsPlainJSONValues() throws {
        let answers: [String: AnswerValue] = ["a": .int(5), "b": .double(72.4), "c": .bool(false), "d": .time(15 * 60 + 5)]
        let json = String(decoding: try JSONEncoder().encode(answers), as: UTF8.self)
        #expect(json.contains("\"d\":\"15:05\""))
        #expect(json.contains("\"c\":false"))

        let decoded = try JSONDecoder().decode([String: AnswerValue].self, from: Data(json.utf8))
        #expect(decoded["a"]?.intValue == 5)
        #expect(decoded["b"]?.doubleValue == 72.4)
        #expect(decoded["c"]?.boolValue == false)
        #expect(decoded["d"]?.minutes == 905)
    }
}

@MainActor
struct QuestionnaireStoreTests {
    @Test func v1StoreMigratesToV2WithoutLosingData() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("migration-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let day = Calendar.current.startOfDay(for: .now)
        let workoutID = UUID()

        do {
            let v1 = Schema(versionedSchema: CockpitSchemaV1.self)
            let container = try ModelContainer(for: v1, configurations: ModelConfiguration(schema: v1, url: url))
            let context = ModelContext(container)
            context.insert(CockpitSchemaV1.HealthWorkout(healthID: workoutID, day: day, start: day, end: day.addingTimeInterval(3600),
                                                         activityTypeRaw: 3000, activityTypeName: "Andere", sourceBundleID: "com.example"))
            let session = CockpitSchemaV1.CompletedSession(day: day, start: day, end: day.addingTimeInterval(3600),
                                                           kind: "handball", durationMin: 60, workoutIDs: [workoutID])
            session.sessionRPE = 7
            session.throwVolume = 2
            context.insert(session)
            let entry = QuestionnaireEntry(day: day, phase: .evening)
            entry.save(answers: ["pain_knee_left_evening": .int(3)], note: "alt")
            context.insert(entry)
            try context.save()
        }

        let v2 = Persistence.currentSchema
        let migrated = try Persistence.open(schema: v2, configuration: ModelConfiguration(schema: v2, url: url))
        let context = ModelContext(migrated)

        let workout = try #require(try context.fetch(FetchDescriptor<HealthWorkout>()).first)
        #expect(workout.healthID == workoutID)
        #expect(workout.isHidden == false)

        let session = try #require(try context.fetch(FetchDescriptor<CompletedSession>()).first)
        #expect(session.sessionRPE == 7)
        #expect(session.throwVolume == 2)
        #expect(session.kneePainLeft == nil)
        #expect(session.minutesPlayed == nil)

        let entry = try #require(try context.fetch(FetchDescriptor<QuestionnaireEntry>()).first)
        #expect(entry.answers["pain_knee_left_evening"] == .int(3))
        #expect(entry.note == "alt")
    }

    @Test func v2StoreMigratesToV3KeepingSessions() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("migration-v2-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let day = Calendar.current.startOfDay(for: .now)

        do {
            let v2 = Schema(versionedSchema: CockpitSchemaV2.self)
            let container = try ModelContainer(for: v2, configurations: ModelConfiguration(schema: v2, url: url))
            let context = ModelContext(container)
            let session = CockpitSchemaV2.CompletedSession(day: day, start: day, end: day.addingTimeInterval(3600),
                                                           kind: "handball", durationMin: 90, workoutIDs: [])
            session.sessionRPE = 6
            session.isMatch = true
            session.minutesPlayed = 40
            context.insert(session)
            try context.save()
        }

        let v3 = Persistence.currentSchema
        let migrated = try Persistence.open(schema: v3, configuration: ModelConfiguration(schema: v3, url: url))
        let session = try #require(try ModelContext(migrated).fetch(FetchDescriptor<CompletedSession>()).first)
        #expect(session.sessionRPE == 6)
        #expect(session.minutesPlayed == 40)
        #expect(session.planUnit == nil)
        #expect(session.effectivePlanUnit == "Spiel")
    }

    @Test func v3StoreMigratesToV4KeepingSessions() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("migration-v3-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let day = Calendar.current.startOfDay(for: .now)

        do {
            let v3 = Schema(versionedSchema: CockpitSchemaV3.self)
            let container = try ModelContainer(for: v3, configurations: ModelConfiguration(schema: v3, url: url))
            let context = ModelContext(container)
            let session = CockpitSchemaV3.CompletedSession(day: day, start: day, end: day.addingTimeInterval(3600),
                                                           kind: "gym", durationMin: 60, workoutIDs: [])
            session.sessionRPE = 7
            session.planUnit = "B"
            session.kneePainLeft = 2
            context.insert(session)
            try context.save()
        }

        let v4 = Persistence.currentSchema
        let migrated = try Persistence.open(schema: v4, configuration: ModelConfiguration(schema: v4, url: url))
        let session = try #require(try ModelContext(migrated).fetch(FetchDescriptor<CompletedSession>()).first)
        #expect(session.sessionRPE == 7)
        #expect(session.planUnit == "B")
        #expect(session.kneePainLeft == 2)
        #expect(session.shoulderPainLeft == nil)
        #expect(session.elbowPain == nil)
    }

    @Test func sorenessRegionOnlyWithSoreness() {
        let region = QuestionCatalog.question("muscle_soreness_region")!
        #expect(!QuestionCatalog.isVisible(region, answers: ["muscle_soreness_level": .int(1)]))
        #expect(QuestionCatalog.isVisible(region, answers: ["muscle_soreness_level": .int(2)]))
    }

    @Test func v4StoreMigratesToV5KeepingSessions() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("migration-v4-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let day = Calendar.current.startOfDay(for: .now)

        do {
            let v4 = Schema(versionedSchema: CockpitSchemaV4.self)
            let container = try ModelContainer(for: v4, configurations: ModelConfiguration(schema: v4, url: url))
            let context = ModelContext(container)
            let session = CockpitSchemaV4.CompletedSession(day: day, start: day, end: day.addingTimeInterval(3600),
                                                           kind: "gym", durationMin: 60, workoutIDs: [])
            session.sessionRPE = 7
            session.shoulderPainLeft = 3
            context.insert(session)
            try context.save()
        }

        let v5 = Persistence.currentSchema
        let migrated = try Persistence.open(schema: v5, configuration: ModelConfiguration(schema: v5, url: url))
        let session = try #require(try ModelContext(migrated).fetch(FetchDescriptor<CompletedSession>()).first)
        #expect(session.sessionRPE == 7)
        #expect(session.shoulderPainLeft == 3)
        #expect(session.shoulderTriggers.isEmpty)
    }

    @Test func v5StoreMigratesToV6AndAcceptsExerciseLogs() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("migration-v5-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let day = Calendar.current.startOfDay(for: .now)

        do {
            let v5 = Schema(versionedSchema: CockpitSchemaV5.self)
            let container = try ModelContainer(for: v5, configurations: ModelConfiguration(schema: v5, url: url))
            let context = ModelContext(container)
            let session = CompletedSession(day: day, start: day, end: day.addingTimeInterval(3600), kind: .gym,
                                           durationMin: 60, workoutIDs: [])
            session.sessionRPE = 6
            session.planUnit = "B"
            context.insert(session)
            try context.save()
        }

        let v6 = Persistence.currentSchema
        let migrated = try Persistence.open(schema: v6, configuration: ModelConfiguration(schema: v6, url: url))
        let context = ModelContext(migrated)
        let session = try #require(try context.fetch(FetchDescriptor<CompletedSession>()).first)
        #expect(session.sessionRPE == 6)
        #expect(session.planUnit == "B")

        let log = ExerciseLog(day: day, planUnit: "B", sessionID: "w1-b", itemID: "w1-b-1", order: 0,
                              exerciseID: "bench", exerciseName: "Bankdrücken", measure: "kg", status: .asPlanned)
        log.value = 80
        log.reps = [5, 5]
        context.insert(log)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<ExerciseLog>()).first?.reps == [5, 5])
    }

    @Test func versionedSchemaStoresEntriesAndSessions() throws {
        let schema = Persistence.currentSchema
        let container = try ModelContainer(
            for: schema,
            migrationPlan: CockpitMigrationPlan.self,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let day = Calendar.current.startOfDay(for: .now)

        let entry = QuestionnaireEntry(day: day, phase: .evening)
        entry.save(answers: ["caffeine_drinks": .int(0), "last_caffeine_time": .time(600)], note: "  ")
        context.insert(entry)

        let workoutID = UUID()
        let session = CompletedSession(day: day, start: day, end: day.addingTimeInterval(3600), kind: .handball,
                                       durationMin: 60, workoutIDs: [workoutID])
        session.sessionRPE = 7
        context.insert(session)
        try context.save()

        let stored = try #require(try context.fetch(FetchDescriptor<QuestionnaireEntry>()).first)
        #expect(stored.answers == ["caffeine_drinks": .int(0)])
        #expect(stored.note == nil)
        #expect(stored.catalogVersion == QuestionCatalog.version)

        let storedSession = try #require(try context.fetch(FetchDescriptor<CompletedSession>()).first)
        #expect(storedSession.load == 420)
        #expect(storedSession.matches(SuggestedSession(kind: .handball, start: day, end: day, workoutIDs: [workoutID], activeMinutes: 60)))
    }
}
