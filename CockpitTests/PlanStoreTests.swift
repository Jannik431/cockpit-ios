import Foundation
import Testing
@testable import Cockpit

/// All plan content here is synthetic.
@MainActor
struct PlanStoreTests {
    private func makeStore() -> (PlanStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("plans-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "plan-tests-\(UUID().uuidString)")!
        return (PlanStore(directory: directory, defaults: defaults), directory)
    }

    private func plan(_ version: Int = 1, writtenAt: String = "2027-01-04T18:30:00+01:00") -> Data {
        Data(#"{"schema_version": \#(version), "written_at": "\#(writtenAt)", "weeks": []}"#.utf8)
    }

    @Test func validationAcceptsKnownVersionAndRejectsOthers() throws {
        let info = try PlanFileInfo.validate(plan())
        #expect(info == PlanFileInfo(schemaVersion: 1, writtenAt: "2027-01-04T18:30:00+01:00"))

        #expect(throws: PlanFileInfo.ValidationError.notJSON) { try PlanFileInfo.validate(Data("kein json".utf8)) }
        #expect(throws: PlanFileInfo.ValidationError.missingSchemaVersion) { try PlanFileInfo.validate(Data(#"{"weeks": []}"#.utf8)) }
        #expect(throws: PlanFileInfo.ValidationError.unsupportedSchemaVersion(2)) { try PlanFileInfo.validate(plan(2)) }
    }

    @Test func newestLoadedPlanIsCurrentAndOlderOnesStay() throws {
        let (store, _) = makeStore()
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        try store.store(plan(writtenAt: "eins"), named: "plan_2027-01-04T1830.json", now: first)
        try store.store(plan(writtenAt: "zwei"), named: "plan_2027-01-11T1900.json", now: first.addingTimeInterval(3600))

        #expect(store.current?.fileName == "plan_2027-01-11T1900.json")
        #expect(store.current?.info.writtenAt == "zwei")
        #expect(store.plans.map(\.fileName) == ["plan_2027-01-11T1900.json", "plan_2027-01-04T1830.json"])

        store.makeCurrent(store.plans[1])
        #expect(store.current?.info.writtenAt == "eins")
    }

    @Test func invalidFileIsNotStored() {
        let (store, directory) = makeStore()
        #expect(throws: PlanFileInfo.ValidationError.self) { try store.store(Data("{}".utf8), named: "plan_x.json") }
        #expect(store.plans.isEmpty)
        #expect(store.current == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("plan_x.json").path))
    }

    @Test func fileNamesStayInsideTheDirectory() {
        #expect(PlanStore.safeFileName("../../evil.json") == "evil.json")
        #expect(PlanStore.safeFileName("plan") == "plan.json")
        #expect(PlanStore.safeFileName("..") == "plan.json")
    }
}
