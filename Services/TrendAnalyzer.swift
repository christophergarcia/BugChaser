import Foundation

enum Timeframe: String, CaseIterable, Identifiable {
    case month = "30D", quarter = "90D", year = "1Y"
    var id: Self { self }

    func start(ending end: Date) -> Date {
        switch self {
        case .month: SampleDay.offset(-29, from: end)
        case .quarter: SampleDay.offset(-89, from: end)
        case .year: SampleDay.offset(1, from: SampleDay.calendar.date(byAdding: .year, value: -1, to: end)!)
        }
    }
}

extension Collection {
    // Chronological chart data resolves an exact midpoint to the earlier observation.
    func nearest(to date: Date, by key: KeyPath<Element, Date>) -> Element? {
        self.min { abs($0[keyPath: key].timeIntervalSince(date)) < abs($1[keyPath: key].timeIntervalSince(date)) }
    }
}

struct DailyPoint: Identifiable, Equatable {
    let date: Date
    let value: Double
    var sampleCount = 1
    var id: Date { date }

    // The stored value is a ratio. Display it per million PMMoV copies for readability.
    var perMillion: Double { value * 1_000_000 }
}

struct SignalSummary {
    var direction: TrendDirection?
    var percentChange: Double?
    var activity: ActivityLevel?
    var weekAverage: Double?

    var trendLabel: String {
        guard let direction else { return "Awaiting samples" }
        guard let percentChange else { return direction.title }
        let signed = percentChange.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
        return "\(direction.title) \(signed)%"
    }
}

struct PathogenSeries {
    let pathogen: Pathogen
    let points: [DailyPoint]
    let isExample: Bool
    let summary: SignalSummary

    init(_ pathogen: Pathogen, records: [SurveillanceRecord]) {
        self.pathogen = pathogen
        let candidates = records.filter { $0.pathogen == pathogen && $0.county == "Kern" }
        let observed = candidates.filter { !$0.isExample }
        isExample = observed.isEmpty && !candidates.isEmpty
        let selected = observed.isEmpty ? candidates : observed
        points = Dictionary(grouping: selected, by: { SampleDay.calendar.startOfDay(for: $0.sampleDate) })
            .map { date, samples in
                DailyPoint(date: date, value: samples.reduce(0) { $0 + $1.normalizedConcentration } / Double(samples.count),
                           sampleCount: samples.count)
            }
            .sorted { $0.date < $1.date }
        summary = TrendAnalyzer.summarize(points)
    }
}

enum TrendAnalyzer {
    static func filter(_ points: [DailyPoint], timeframe: Timeframe, ending end: Date) -> [DailyPoint] {
        let start = timeframe.start(ending: end)
        return points.filter { $0.date >= start && $0.date <= end }.sorted { $0.date < $1.date }
    }

    // Keep gaps proportional to elapsed time. A flat zero series stays on the baseline.
    static func sparkline(_ points: [DailyPoint], start: Date, end: Date) -> [CGPoint] {
        let duration = end.timeIntervalSince(start)
        guard duration > 0 else { return [] }
        let maxValue = points.map(\.value).max() ?? 0
        return points.map { point in
            let x = point.date.timeIntervalSince(start) / duration
            let y = maxValue > 0 ? point.value / maxValue : 0
            return CGPoint(x: x, y: 1 - y)
        }
    }

    static func summarize(_ input: [DailyPoint]) -> SignalSummary {
        let points = input.sorted { $0.date < $1.date }
        guard let end = points.last?.date else { return SignalSummary() }

        func average(since start: Date, through last: Date) -> Double? {
            var sum = 0.0
            var count = 0
            for p in points where p.date >= start && p.date <= last {
                sum += p.value * Double(p.sampleCount)
                count += p.sampleCount
            }
            return count == 0 ? nil : sum / Double(count)
        }

        var result = SignalSummary()
        if let recent = average(since: SampleDay.offset(-13, from: end), through: end),
           let prior = average(since: SampleDay.offset(-27, from: end), through: SampleDay.offset(-14, from: end)) {
            if prior > 0 {
                let change = (recent - prior) / prior * 100
                result.percentChange = change
                // Discard floating-point noise around the two inclusive steady boundaries.
                let boundaryChange = (change * 1e9).rounded() / 1e9
                result.direction = boundaryChange > 15 ? .rising : (boundaryChange < -15 ? .falling : .steady)
            } else {
                result.direction = recent > 0 ? .rising : .steady
                result.percentChange = recent == 0 ? 0 : nil
            }
        }

        // End each historical window on an observed day. Gaps never become zero measurements.
        let weekStart = SampleDay.offset(-6, from: end)
        guard let current = average(since: weekStart, through: end) else { return result }
        result.weekAverage = current
        var history: [Double] = []
        var left = 0
        var sum = 0.0
        var count = 0
        for (right, point) in points.enumerated() where point.date < weekStart {
            let start = SampleDay.offset(-6, from: point.date)
            while left < right && points[left].date < start {
                sum -= points[left].value * Double(points[left].sampleCount)
                count -= points[left].sampleCount
                left += 1
            }
            sum += point.value * Double(point.sampleCount)
            count += point.sampleCount
            history.append(sum / Double(count))
        }
        guard !history.isEmpty else { return result }
        let below = history.filter { $0 < current }.count
        let tied = history.filter { $0 == current }.count
        let percentile = (Double(below) + 0.5 * Double(tied)) / Double(history.count)
        switch percentile {
        case _ where current == 0, ..<0.4: result.activity = .low
        case ..<0.75: result.activity = .moderate
        case ..<0.9: result.activity = .high
        default: result.activity = .veryHigh
        }
        return result
    }
}
