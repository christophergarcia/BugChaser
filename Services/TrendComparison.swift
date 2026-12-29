import Foundation
import SwiftData

/// Materialize observed values once, so scrubbing either chart never queries SwiftData.
struct ComparisonHistory {
    typealias Series = ReportMix.Series
    let values: [Series: [DailyPoint]]

    init(context: ModelContext, now: Date = .now) throws {
        var rows: [Series: [DailyPoint]] = [:]
        let records = try context.fetch(FetchDescriptor<SurveillanceRecord>()).filter {
            !$0.isExample && $0.normalizedConcentration.isFinite && $0.normalizedConcentration >= 0
        }
        for pathogen in Pathogen.allCases where pathogen != .measles {
            let series = pathogen.reportSeries
            rows[series] = PathogenSeries(pathogen, records: records).points.map {
                DailyPoint(date: $0.date, value: $0.perMillion, sampleCount: $0.sampleCount)
            }
        }
        for day in try context.fetch(FetchDescriptor<MeaslesDay>()) {
            rows[.measles, default: []].append(DailyPoint(date: day.date, value: day.detected ? 1 : 0))
        }
        for report in try context.fetch(FetchDescriptor<ValleyFeverReport>()) {
            guard let cases = report.cases, cases >= 0 else { continue }
            rows[.valleyFever, default: []].append(DailyPoint(date: report.cutoff, value: Double(cases)))
        }
        for week in try context.fetch(FetchDescriptor<RegionalWeek>()) {
            guard let feed = CDCRegionalFeed(rawValue: week.dataset), (0...100).contains(week.percent) else { continue }
            rows[feed.series, default: []].append(DailyPoint(date: week.date, value: week.percent))
        }
        values = rows.mapValues { points in
            points.filter { $0.date <= now && $0.value.isFinite }.sorted { $0.date < $1.date }
        }
    }

    var available: [Series] { Series.allCases.filter { values[$0]?.isEmpty == false } }
}

struct TrendComparison {
    typealias Series = ReportMix.Series

    struct Point: Identifiable {
        let observation: DailyPoint
        let position: Date
        let segment: Int
        var id: Date { observation.date }
    }

    struct Panel {
        let series: Series
        let current: [Point]
        let earlier: [Point]

        init(series: Series, points: [DailyPoint], range: ClosedRange<Date>, yearsBack: Int) {
            self.series = series
            func layer(_ years: Int) -> [Point] {
                var result: [Point] = []
                var segment = 0
                for point in points {
                    guard let position = TrendComparison.align(point.date, for: series, years: years),
                          range.contains(position) else { continue }
                    if let last = result.last {
                        let maxGap = series.isRegional ? 7 : 14
                        if point.date > SampleDay.offset(maxGap, from: last.observation.date) { segment += 1 }
                    }
                    result.append(Point(observation: point, position: position, segment: segment))
                }
                return result
            }
            current = layer(0)
            earlier = yearsBack > 0 ? layer(yearsBack) : []
        }

        var units: String {
            if let feed = series.regionalFeed {
                return feed.isEnteric ? "\(feed.region) · % positive, 3-week average" : "\(feed.region) · % positive weekly"
            }
            return switch series {
            case .measles: "Kern wastewater · detection by test day"
            case .valleyFever: "Kern · preliminary cases year to date"
            default: "Kern wastewater · copies per million PMMoV"
            }
        }

        func formatted(_ value: Double) -> String {
            if series.isRegional { return (value / 100).formatted(.percent.precision(.fractionLength(2))) }
            return switch series {
            case .measles: value == 1 ? "Detected" : "Not detected"
            case .valleyFever: value.formatted()
            default: value.formatted(.number.precision(.significantDigits(1...4)))
            }
        }
    }

    let range: ClosedRange<Date>
    let panels: [Panel]
    let dates: [Date]

    init?(values: [Series: [DailyPoint]], first: Series, second: Series, timeframe: Timeframe, yearsBack: Int) {
        let keys = [first, second]
        guard let end = keys.compactMap({ values[$0]?.last?.date }).max() else { return nil }
        let window = timeframe.start(ending: end)...end
        range = window
        panels = keys.map { Panel(series: $0, points: values[$0] ?? [], range: window, yearsBack: yearsBack) }
        dates = Set(panels.flatMap { ($0.current + $0.earlier).map(\.position) }).sorted()
    }

    // Lab weeks stay on the same weekday. Other observations keep month and day,
    // except monthly cutoffs which retain their month-end meaning across leap years.
    static func align(_ date: Date, for series: Series, years: Int) -> Date? {
        guard years > 0 else { return date }
        if series.isRegional { return SampleDay.offset(364 * years, from: date) }
        let cal = SampleDay.calendar
        guard let shifted = cal.date(byAdding: .year, value: years, to: date) else { return nil }
        if series == .valleyFever, cal.component(.day, from: SampleDay.offset(1, from: date)) == 1,
           let month = cal.dateInterval(of: .month, for: shifted) {
            return SampleDay.offset(-1, from: month.end)
        }
        guard cal.component(.day, from: date) == cal.component(.day, from: shifted) else { return nil }
        return shifted
    }
}
