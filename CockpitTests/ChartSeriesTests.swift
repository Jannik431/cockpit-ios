import Foundation
import Testing
@testable import Cockpit

struct ChartSeriesTests {
    private let days = (0..<7).map { Date(timeIntervalSince1970: 1_790_000_000 + Double($0) * 86_400) }

    @Test func gapsStartNewSegmentsAndMarkIsolatedPoints() {
        // Values on days 0, 1, 3, 5, 6 → segments [0, 1], [3], [5, 6].
        let values = Dictionary(uniqueKeysWithValues: [0, 1, 3, 5, 6].map { (days[$0], Double($0)) })
        let points = ChartSeries.points(days: days, values: values)
        #expect(points.map(\.segment) == [0, 0, 1, 2, 2])
        #expect(points.map(\.isolated) == [false, false, true, false, false])
    }

    @Test func rollingMeanNeedsEnoughValuesInWindow() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let start = utc.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let days = (0..<10).map { utc.date(byAdding: .day, value: $0, to: start)! }
        // Values on days 0–4 and 9; days 5–8 missing.
        var values: [Date: Double] = [:]
        for (index, value) in [(0, 10.0), (1, 20), (2, 30), (3, 40), (4, 50), (9, 100)] { values[days[index]] = value }

        let mean = ChartSeries.rollingMean(days: days, values: values, window: 7, minimumValues: 4, calendar: utc)
        #expect(mean[days[2]] == nil)            // only 3 values so far
        #expect(mean[days[3]] == 25)
        #expect(mean[days[6]] == 30)             // days 0–6 → 10…50
        #expect(mean[days[7]] == 35)             // days 1–7 → 20, 30, 40, 50
        #expect(mean[days[8]] == nil)            // days 2–8 → only 30, 40, 50
        #expect(mean[days[9]] == nil)            // days 3–9 → 40, 50, 100 → only 3 values
    }

    @Test func weighInGapsAreBridgedUpToMaxGap() {
        // Weigh-ins every other day stay one line; a gap longer than maxGap still breaks it.
        let values = Dictionary(uniqueKeysWithValues: [0, 2, 3, 6].map { (days[$0], Double($0)) })
        #expect(ChartSeries.points(days: days, values: values, maxGap: 1).map(\.segment) == [0, 0, 0, 1])
        #expect(ChartSeries.points(days: days, values: values, maxGap: 2).map(\.segment) == [0, 0, 0, 0])
    }

    @Test func leadingGapDoesNotCreateEmptySegment() {
        let values = [days[2]: 1.0, days[3]: 2.0]
        #expect(ChartSeries.points(days: days, values: values).map(\.segment) == [0, 0])
    }

    @Test func normRangeIsLinearOrLogarithmic() {
        let linear = Baseline(windowDays: 30, count: 30, median: 60, mad: 2)
        let range = BaselineCalculator.normRange(linear, logScale: false)
        #expect(abs(range.lowerBound - (60 - 2 * 1.4826)) < 1e-9)
        #expect(abs(range.upperBound - (60 + 2 * 1.4826)) < 1e-9)

        // On the log scale the range is symmetric as a ratio: lower × upper = median².
        let log = Baseline(windowDays: 30, count: 30, median: 40, mad: 0.2)
        let logRange = BaselineCalculator.normRange(log, logScale: true)
        #expect(abs(logRange.lowerBound * logRange.upperBound - 1600) < 1e-6)
        #expect(logRange.lowerBound < 40 && logRange.upperBound > 40)
    }
}
