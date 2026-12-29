import Foundation

/// Age of the observations, independent of when the device last contacted the feed.
struct ReportAge {
    static func limit(monthly: Bool) -> Int { monthly ? 45 : 14 }

    let days: Int?
    let isOlder: Bool

    init(_ date: Date?, monthly: Bool = false, now: Date = .now) {
        let calendar = SampleDay.calendar
        days = date.flatMap {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: $0),
                                    to: calendar.startOfDay(for: now)).day
        }
        isOlder = (days ?? 0) > Self.limit(monthly: monthly)
    }

    var label: String {
        guard let days else { return "No reports" }
        switch days {
        case ..<0: return "Future date"
        case 0: return "Today"
        case 1: return "1 day old"
        default: return "\(days) days old"
        }
    }
}

struct YearComparison {
    enum Measure {
        case concentration, detections, positivity, cases

        var description: String {
            switch self {
            case .concentration: "7-day average · copies per million PMMoV"
            case .detections: "Detection days out of days tested · 7 days"
            case .positivity: "Tests positive · 52 weeks apart"
            case .cases: "Preliminary year-to-date cases"
            }
        }
    }

    struct Reading {
        let date: Date
        let value: Double
        let count: Int
    }

    let measure: Measure
    let recent: Reading
    let prior: Reading?

    // Input is chronological, with one point per observed day. Missing days carry no weight.
    init?(_ points: [DailyPoint], measure: Measure) {
        guard let end = points.last?.date else { return nil }
        self.measure = measure
        let lastYear = measure == .positivity ? SampleDay.offset(-364, from: end)
            : SampleDay.calendar.date(byAdding: .year, value: -1, to: end)!
        func reading(ending date: Date) -> Reading? {
            let start = SampleDay.offset(measure == .positivity ? 0 : -6, from: date)
            var sum = 0.0, count = 0
            for point in points.reversed() {
                if point.date < start { break }
                guard point.date <= date, point.value.isFinite, point.value >= 0, point.sampleCount > 0 else { continue }
                let weight = measure == .concentration ? point.sampleCount : 1
                sum += point.value * Double(weight)
                count += weight
            }
            guard count > 0, sum.isFinite else { return nil }
            return Reading(date: date, value: measure == .detections ? sum : sum / Double(count), count: count)
        }
        guard let latest = reading(ending: end) else { return nil }
        recent = latest
        prior = reading(ending: lastYear)
    }

    init?(current: ValleyFeverReport, reports: [ValleyFeverReport]) {
        guard let cases = current.cases else { return nil }
        measure = .cases
        recent = Reading(date: current.cutoff, value: Double(cases), count: 1)
        prior = current.priorYear(in: reports).flatMap { report in
            report.cases.map { Reading(date: report.cutoff, value: Double($0), count: 1) }
        }
    }

    func formatted(_ reading: Reading) -> String {
        switch measure {
        case .concentration: (reading.value * 1_000_000).formatted(.number.precision(.significantDigits(1...4)))
        case .detections: "\(reading.value.formatted()) of \(reading.count)"
        case .positivity: (reading.value / 100).formatted(.percent.precision(.fractionLength(2)))
        case .cases: reading.value.formatted()
        }
    }

    var difference: String? {
        guard let prior else { return nil }
        let delta = recent.value - prior.value
        switch measure {
        case .detections: return nil // Testing coverage can differ between weeks.
        case .positivity:
            let change = delta.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always(includingZero: false)))
            return "\(change) percentage points"
        case .cases, .concentration:
            guard delta != 0 else { return "Unchanged" }
            guard prior.value > 0 else { return "Up from zero" }
            let fraction = abs(delta) / prior.value
            let change = fraction < 0.001 ? "<0.1%" : fraction.formatted(.percent.precision(.fractionLength(0...1)))
            return "\(change) \(delta > 0 ? "higher" : "lower")"
        }
    }
}
