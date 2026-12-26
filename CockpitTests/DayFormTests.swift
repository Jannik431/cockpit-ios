import Foundation
import Testing
@testable import Cockpit

/// Morning readiness and strength form. All values are synthetic.
struct DayFormTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private var today: Date { PlanDate.day("2027-02-10", calendar: berlin)! }
    private func day(_ offset: Int) -> Date { berlin.date(byAdding: .day, value: offset, to: today)! }

    /// 14 usual mornings (sleep 5, energy 5, motivation 6, soreness 2, stress 2) plus `today`.
    private func morning(_ today: [String: Int]) -> [Date: [String: Int]] {
        var result: [Date: [String: Int]] = [:]
        for offset in 1...14 {
            result[day(-offset)] = ["sleep_quality": 5, "energy": 5, "training_motivation": 6, "muscle_soreness_level": 2, "stress_level": 2]
        }
        result[self.today] = today
        return result
    }

    private let usual = ["sleep_quality": 5, "energy": 5, "training_motivation": 6, "muscle_soreness_level": 2, "stress_level": 2]

    private func assess(_ answers: [String: Int], body: [MetricAssessment] = [], knee: PainLight? = .green,
                        shoulder: PainLight? = .green, load: Double? = 1.0, history: Bool = true) -> DayForm? {
        DayFormCalculator.assess(on: today, morning: history ? morning(answers) : [today: answers], body: body,
                                 knee: knee, shoulder: shoulder, loadRatio: load, calendar: berlin)
    }

    /// A norm of 20 days around `median` with some spread, plus `value` today.
    private func assessment(_ metric: BaselineMetric, median: Double, value: Double) -> MetricAssessment {
        var values: [Date: Double] = [today: value]
        for offset in 1...20 { values[day(-offset)] = median + Double(offset % 3 - 1) * median * 0.05 }
        return BaselineCalculator.assess(metric, on: today, values: values, calendar: berlin)
    }

    @Test func missingMorningCheckMeansNoAssessment() {
        #expect(DayFormCalculator.assess(on: today, morning: [:], body: [], knee: nil, shoulder: nil, loadRatio: nil, calendar: berlin) == nil)
    }

    @Test func usualMorningIsReady() {
        let form = assess(usual)
        #expect(form?.level == .ready)
        #expect(form?.signals.isEmpty == true)
    }

    @Test func feelingsCompareWithThePersonalMedian() {
        var answers = usual
        answers["energy"] = 3                          // 2 below usual → slight
        #expect(assess(answers)?.signals.map(\.text) == ["Energie 3 (sonst 5)"])
        #expect(assess(answers)?.level == .normal)

        answers["stress_level"] = 5                    // 3 above usual → clear
        let form = assess(answers)
        #expect(form?.points == 3)
        #expect(form?.level == .easy)
        #expect(form?.signals.first?.text == "Stress 5 (sonst 2)")

        // Without enough history only the worst two values of a scale count.
        func firstDay(energy: Int) -> DayForm? { assess(["energy": energy, "sleep_quality": 4, "stress_level": 4], history: false) }
        #expect(firstDay(energy: 3)?.level == .ready)
        #expect(firstDay(energy: 2)?.signals.first?.strength == .slight)
        #expect(firstDay(energy: 1)?.signals.first?.strength == .clear)
    }

    @Test func needsThreeFeelings() {
        #expect(assess(["energy": 6]) == nil)
        #expect(assess(["energy": 5, "stress_level": 2, "illness": 0, "pain_knee_right_morning": 0]) == nil)   // only two feelings
        #expect(assess(["energy": 5, "stress_level": 2, "sleep_quality": 5])?.level == .ready)
        #expect(DayFormCalculator.missingFeelings(in: ["energy": 5, "illness": 0]) == 2)
        #expect(DayFormCalculator.missingFeelings(in: usual) == 0)

        // A hard stop is never hidden by missing answers.
        #expect(assess(["illness": 2])?.level == .rest)
        #expect(assess(["energy": 5], knee: .red)?.level == .rest)
        #expect(assess(["illness": 1]) == nil)
    }

    @Test func bodyJointsAndLoadAddSignals() {
        let shortSleep = assessment(.sleep, median: 450, value: 330)       // 5:30 h against 7:30 h
        let form = assess(usual, body: [shortSleep], knee: .yellow, load: 1.4)
        #expect(form?.signals.contains { $0.id == "sleep" && $0.strength == .clear } == true)
        #expect(form?.signals.contains { $0.text == "Knie Gelb" } == true)
        #expect(form?.signals.contains { $0.text == "Last 7 Tage +40 % über dem Schnitt" && $0.strength == .slight } == true)
        #expect(form?.level == .easy)                                      // 2 + 1 + 1

        let goodSleep = assessment(.sleep, median: 450, value: 520)       // more sleep is never a signal
        #expect(assess(usual, body: [goodSleep])?.level == .ready)
    }

    @Test func hardStopsOverrideThePoints() {
        var sick = usual
        sick["illness"] = 2
        #expect(assess(sick)?.level == .rest)
        var slightlySick = usual
        slightlySick["illness"] = 1
        #expect(assess(slightlySick)?.level == .easy)
        #expect(assess(usual, shoulder: .red)?.level == .rest)
    }

    @Test func manySignalsMeanRest() {
        let answers = ["sleep_quality": 2, "energy": 2, "training_motivation": 3, "muscle_soreness_level": 6, "stress_level": 2]
        #expect(assess(answers)?.level == .rest)                          // 2 + 2 + 2 + 2 = 8 points
    }

    // MARK: Strength form

    private func row(_ exercise: String, day offset: Int, value: Double, reps: [Int], rir: Int, role: String? = "top") -> TrainingLogRow {
        TrainingLogRow(day: day(offset), unit: "A", sessionID: "s", itemID: "i\(offset)", exerciseID: exercise, exerciseName: exercise,
                       role: role, measure: "kg", value: value, reps: reps, rirLastSet: rir, status: .asPlanned, recordedAt: day(offset))
    }

    @Test func todayComparesWithTheLastThreeAndTheBest() {
        let history = [row("trap_bar", day: -21, value: 130, reps: [5], rir: 1),    // 156 (best)
                       row("trap_bar", day: -14, value: 120, reps: [5], rir: 1),    // 144
                       row("trap_bar", day: -7, value: 120, reps: [5], rir: 2),     // 148
                       row("trap_bar", day: -3, value: 120, reps: [4], rir: 1)]     // 140
        let usual = PerformanceForm.compare(today: 144, history: history)
        #expect(usual.vsRecent.map { abs($0) < 0.001 } == true)                    // mean of 144, 148, 140 = 144
        #expect(!usual.isBest)
        #expect(PerformanceForm.compare(today: 158, history: history).isBest)
        #expect(PerformanceForm.compare(today: 136.8, history: history).vsRecent.map { abs($0 + 0.05) < 0.001 } == true)
        #expect(PerformanceForm.compare(today: 140, history: []) == .init(vsRecent: nil, isBest: false))
        #expect(PerformanceForm.percent(0.031) == "+3 %")
        #expect(PerformanceForm.percent(-0.06) == "−6 %")
    }

    @Test func liftsShowShareOfBestAndTrend() {
        let rows = [row("trap_bar", day: -28, value: 110, reps: [5], rir: 1),
                    row("trap_bar", day: -21, value: 112.5, reps: [5], rir: 1),
                    row("trap_bar", day: -14, value: 117.5, reps: [5], rir: 1),
                    row("trap_bar", day: -7, value: 120, reps: [5], rir: 1),
                    row("bench", day: -10, value: 85, reps: [5], rir: 1),
                    row("bench", day: -3, value: 80, reps: [5], rir: 1),
                    row("row_cable", day: -3, value: 90, reps: [10], rir: 2, role: nil),        // one entry only
                    row("old_lift", day: -90, value: 50, reps: [5], rir: 1),
                    row("old_lift", day: -80, value: 50, reps: [5], rir: 1)]                    // not trained lately
        let lifts = PerformanceForm.lifts(rows: rows, today: today, calendar: berlin)
        #expect(lifts.map(\.exerciseID) == ["trap_bar", "bench"])
        #expect(lifts[0].trend == .up)
        #expect(lifts[0].shareOfBest == 1)
        #expect(lifts[1].trend == nil)                                                    // fewer than four entries
        #expect(abs(lifts[1].shareOfBest - 80.0 / 85) < 0.0001)
    }
}
