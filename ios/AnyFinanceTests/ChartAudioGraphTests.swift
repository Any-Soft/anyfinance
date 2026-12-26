import Accessibility
import Foundation
import Testing
@testable import AnyFinance

private let locale = Locale(identifier: "en_US")

private func spendingDay(
    _ day: Int,
    current: Decimal?,
    previous: Decimal,
    currentLabel: String? = nil,
    previousLabel: String? = nil
) -> SpendingChartDay {
    SpendingChartDay(
        day: day,
        currentDateLabel: currentLabel ?? "Dec \(day)",
        previousDateLabel: previousLabel ?? "Nov \(day)",
        currentTotal: current,
        previousTotal: previous
    )
}

private func balancePoint(_ day: Int, _ value: Decimal, month: Int = 12) -> BalancePoint {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    return BalancePoint(date: date, value: value)
}

private func numericAxis(_ axis: any AXDataAxisDescriptor) throws -> AXNumericDataAxisDescriptor {
    try #require(axis as? AXNumericDataAxisDescriptor)
}

// AXDataPointValue.number is NS_REFINED_FOR_SWIFT, so Swift sees it as __number.
private func xValue(_ point: AXDataPoint) -> Double {
    point.xValue.__number
}

private func yValue(_ point: AXDataPoint) -> Double? {
    point.yValue?.__number
}

@MainActor
@Suite("Monthly spending Audio Graph")
struct MonthlySpendingChartDescriptorTests {
    @Test func emptyDaysStayNonDegenerateAndSummarizeClearly() throws {
        let descriptor = MonthlySpendingChartDescriptor(days: [], metric: .spending, locale: locale)
        let chart = descriptor.makeChartDescriptor()

        #expect(chart.title == "Monthly spending comparison")
        #expect(!(chart.summary ?? "").isEmpty)
        #expect(chart.summary?.localizedCaseInsensitiveContains("no monthly spending") == true)

        let xAxis = try numericAxis(chart.xAxis)
        let yAxis = try #require(chart.yAxis)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(xAxis.range == 1...2)
        #expect(xAxis.valueDescriptionProvider(1) == "Day 1")
        #expect(xAxis.valueDescriptionProvider(15.4) == "Day 15")

        #expect(chart.series.count == 2)
        #expect(chart.series[0].name == "Current month")
        #expect(chart.series[1].name == "Previous month")
        #expect(chart.series[0].isContinuous)
        #expect(chart.series[1].isContinuous)
        #expect(chart.series[0].dataPoints.isEmpty)
        #expect(chart.series[1].dataPoints.isEmpty)
    }

    @Test func partialMonthExcludesFutureCurrentDaysFromCurrentSeries() throws {
        let days = (1...31).map { day in
            spendingDay(day, current: day <= 15 ? Decimal(day * 10) : nil, previous: Decimal(day * 8))
        }
        let descriptor = MonthlySpendingChartDescriptor(days: days, metric: .spending, locale: locale)
        let chart = descriptor.makeChartDescriptor()

        #expect(chart.series[0].dataPoints.count == 15)
        #expect(chart.series[1].dataPoints.count == 31)
        #expect(chart.series[0].dataPoints.map(xValue) == (1...15).map(Double.init))
        #expect(chart.series[1].dataPoints.map(xValue) == (1...31).map(Double.init))
        #expect(chart.series[0].dataPoints.map(yValue) == (1...15).map { Double($0 * 10) })
        #expect(chart.series[1].dataPoints.map(yValue) == (1...31).map { Double($0 * 8) })
        #expect(chart.series[0].dataPoints.last?.label == "Dec 15")
        #expect(chart.series[1].dataPoints.last?.label == "Nov 31")
        let lastCurrent = try #require(chart.series[0].dataPoints.last)
        #expect(yValue(lastCurrent) == 150)
        #expect(yValue(chart.series[1].dataPoints[14]) == 120)

        let summary = try #require(chart.summary)
        #expect(!summary.isEmpty)
        #expect(summary.contains("Dec 15"))
        #expect(summary.contains(AmountFormat.string(150, kind: .balance, locale: locale)))
        #expect(summary.contains(AmountFormat.string(120, kind: .balance, locale: locale)))

        let xAxis = try numericAxis(chart.xAxis)
        #expect(xAxis.range == 1...31)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        let yAxis = try #require(chart.yAxis)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
    }

    @Test func fullMonthIncludesEveryDayInBothSeries() throws {
        let days = (1...30).map { day in
            spendingDay(day, current: Decimal(day * 12), previous: Decimal(day * 9))
        }
        let chart = MonthlySpendingChartDescriptor(days: days, metric: .spending, locale: locale)
            .makeChartDescriptor()

        #expect(chart.series[0].dataPoints.count == 30)
        #expect(chart.series[1].dataPoints.count == 30)
        let firstCurrent = try #require(chart.series[0].dataPoints.first)
        let firstPrevious = try #require(chart.series[1].dataPoints.first)
        #expect(xValue(firstCurrent) == 1)
        #expect(yValue(firstCurrent) == 12)
        #expect(firstCurrent.label == "Dec 1")
        #expect(xValue(firstPrevious) == 1)
        #expect(yValue(firstPrevious) == 9)
        #expect(firstPrevious.label == "Nov 1")
        #expect(!(chart.summary ?? "").isEmpty)
        #expect(chart.summary?.contains("Dec 30") == true)
    }

    @Test func negativeAndSurplusValuesKeepAxisRangeValid() throws {
        let days = [
            spendingDay(1, current: 40, previous: 10),
            spendingDay(2, current: -25, previous: -5),
            spendingDay(3, current: -80, previous: 15),
        ]
        let chart = MonthlySpendingChartDescriptor(days: days, metric: .net, locale: locale)
            .makeChartDescriptor()

        let yAxis = try #require(chart.yAxis)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(yAxis.range.lowerBound <= -80)
        #expect(yAxis.range.upperBound >= 40)
        #expect(yAxis.valueDescriptionProvider(-80).contains(AmountFormat.minus) || yAxis.valueDescriptionProvider(-80).contains("-"))
        #expect(chart.title == "Monthly net comparison")
        #expect(chart.summary?.contains(AmountFormat.string(-80, kind: .balance, locale: locale)) == true)
        #expect(chart.series[0].dataPoints.count == 3)
    }

    @Test func equalValuesStillProduceANonDegenerateYAxis() throws {
        let days = (1...7).map { spendingDay($0, current: 50, previous: 50) }
        let chart = MonthlySpendingChartDescriptor(days: days, metric: .income, locale: locale)
            .makeChartDescriptor()
        let yAxis = try #require(chart.yAxis)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(chart.title == "Monthly income comparison")
        #expect(!(chart.summary ?? "").isEmpty)
    }

    @Test func noCurrentMonthValuesUsesFallbackSummary() throws {
        let days = (1...10).map { spendingDay($0, current: nil, previous: Decimal($0 * 5)) }
        let chart = MonthlySpendingChartDescriptor(days: days, metric: .spending, locale: locale)
            .makeChartDescriptor()

        #expect(chart.series[0].dataPoints.isEmpty)
        #expect(chart.series[1].dataPoints.count == 10)
        let summary = try #require(chart.summary)
        #expect(!summary.isEmpty)
        #expect(summary.localizedCaseInsensitiveContains("no current-month spending"))
        #expect(summary.contains(AmountFormat.string(50, kind: .balance, locale: locale)))
    }

    @Test(arguments: SpendingMetric.allCases)
    func everyMetricHasTitleSummaryAndValidAxes(metric: SpendingMetric) throws {
        let days = [
            spendingDay(1, current: 20, previous: 10),
            spendingDay(2, current: 35, previous: 18),
        ]
        let chart = MonthlySpendingChartDescriptor(days: days, metric: metric, locale: locale)
            .makeChartDescriptor()

        #expect(chart.title == "Monthly \(metric.title.lowercased()) comparison")
        #expect(!(chart.summary ?? "").isEmpty)
        let xAxis = try numericAxis(chart.xAxis)
        let yAxis = try #require(chart.yAxis)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(yAxis.valueDescriptionProvider(35) == AmountFormat.string(35, kind: .balance, locale: locale))
        #expect(chart.series.map(\.name) == ["Current month", "Previous month"])
    }
}

@MainActor
@Suite("Mono area chart Audio Graph")
struct MonoAreaChartDescriptorTests {
    @Test func emptyPointsUseFallbackSummaryAndSafeAxes() throws {
        let descriptor = MonoAreaChartDescriptor(points: [], title: "Net worth", locale: locale)
        let chart = descriptor.makeChartDescriptor()

        #expect(descriptor.accessibilityValueSummary == "No data available")
        #expect(chart.title == "Net worth")
        #expect(chart.summary == "No data available")
        #expect(chart.series.count == 1)
        #expect(chart.series[0].name == "Net worth")
        #expect(chart.series[0].dataPoints.isEmpty)
        #expect(chart.series[0].isContinuous)

        let xAxis = try numericAxis(chart.xAxis)
        let yAxis = try #require(chart.yAxis)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(xAxis.range.upperBound - xAxis.range.lowerBound >= 86_400)
    }

    @Test func singlePointKeepsDegenerateAxesSafeAndSpeaksTheValue() throws {
        let amount: Decimal = 1_234
        let point = balancePoint(15, amount)
        let descriptor = MonoAreaChartDescriptor(points: [point], title: "Balance", locale: locale)
        let chart = descriptor.makeChartDescriptor()
        let formatted = AmountFormat.string(amount, kind: .balance, locale: locale)

        #expect(descriptor.accessibilityValueSummary == formatted)
        #expect(chart.summary == formatted)
        #expect(chart.series[0].dataPoints.count == 1)
        let only = chart.series[0].dataPoints[0]
        #expect(xValue(only) == point.date.timeIntervalSinceReferenceDate)
        #expect(yValue(only) == point.doubleValue)
        #expect(only.label == point.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)))

        let xAxis = try numericAxis(chart.xAxis)
        let yAxis = try #require(chart.yAxis)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(xAxis.range.contains(point.date.timeIntervalSinceReferenceDate))
        #expect(!xAxis.valueDescriptionProvider(point.date.timeIntervalSinceReferenceDate).isEmpty)
        #expect(yAxis.valueDescriptionProvider(point.doubleValue) == formatted)
    }

    @Test func multiPointTrendSummarizesStartToEnd() throws {
        let points = [
            balancePoint(1, 1_000),
            balancePoint(8, 1_150),
            balancePoint(15, 1_400),
        ]
        let descriptor = MonoAreaChartDescriptor(points: points, title: "Net worth", locale: locale)
        let chart = descriptor.makeChartDescriptor()
        let summary = descriptor.accessibilityValueSummary

        #expect(summary.contains(AmountFormat.string(1_000, kind: .balance, locale: locale)))
        #expect(summary.contains(AmountFormat.string(1_400, kind: .balance, locale: locale)))
        #expect(summary.localizedCaseInsensitiveContains("up"))
        #expect(chart.summary == summary)
        #expect(chart.series.count == 1)
        #expect(chart.series[0].dataPoints.count == 3)
        #expect(chart.series[0].isContinuous)

        let xAxis = try numericAxis(chart.xAxis)
        let yAxis = try #require(chart.yAxis)
        #expect(xAxis.range.lowerBound == points.first?.date.timeIntervalSinceReferenceDate)
        #expect(xAxis.range.upperBound == points.last?.date.timeIntervalSinceReferenceDate)
        #expect(yAxis.range == 1_000...1_400)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
    }

    @Test func comparisonSeriesIsIncludedOnlyWhenPresent() throws {
        let points = [balancePoint(1, 100), balancePoint(2, 120)]
        let comparison = [balancePoint(1, 90, month: 11), balancePoint(2, 95, month: 11)]

        let without = MonoAreaChartDescriptor(points: points, title: "Spending", locale: locale)
            .makeChartDescriptor()
        #expect(without.series.map(\.name) == ["Spending"])

        let withComparison = MonoAreaChartDescriptor(
            points: points, comparison: comparison, title: "Spending", locale: locale
        ).makeChartDescriptor()
        #expect(withComparison.series.map(\.name) == ["Spending", "Comparison"])
        #expect(withComparison.series[1].isContinuous)
        #expect(withComparison.series[1].dataPoints.count == 2)
        let firstComparison = withComparison.series[1].dataPoints[0]
        #expect(xValue(firstComparison) == comparison[0].date.timeIntervalSinceReferenceDate)
        #expect(yValue(firstComparison) == 90)
        #expect(
            firstComparison.label
                == comparison[0].date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
        )

        let xAxis = try numericAxis(withComparison.xAxis)
        #expect(xAxis.range.lowerBound == comparison.first?.date.timeIntervalSinceReferenceDate)
        #expect(xAxis.range.upperBound == points.last?.date.timeIntervalSinceReferenceDate)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        let yAxis = try #require(withComparison.yAxis)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
    }

    @Test func identicalTimestampsAndBalancesStillHaveValidRanges() throws {
        let date = balancePoint(4, 50).date
        let points = [
            BalancePoint(date: date, value: 50),
            BalancePoint(date: date, value: 50),
        ]
        let chart = MonoAreaChartDescriptor(points: points, title: "Balance", locale: locale)
            .makeChartDescriptor()

        let xAxis = try numericAxis(chart.xAxis)
        let yAxis = try #require(chart.yAxis)
        #expect(xAxis.range.lowerBound < xAxis.range.upperBound)
        #expect(yAxis.range.lowerBound < yAxis.range.upperBound)
        #expect(!(chart.summary ?? "").isEmpty)
    }

    @Test func downwardTrendUsesDownWording() {
        let points = [balancePoint(1, 800), balancePoint(10, 500)]
        let summary = MonoAreaChartDescriptor(points: points, title: "Balance", locale: locale)
            .accessibilityValueSummary
        #expect(summary.localizedCaseInsensitiveContains("down"))
        #expect(summary.contains(AmountFormat.string(800, kind: .balance, locale: locale)))
        #expect(summary.contains(AmountFormat.string(500, kind: .balance, locale: locale)))
    }
}
