import Foundation

/// Each series keeps its original units and geography. Weeks end on its last report's weekday.
struct OutbreakRadar: Identifiable {
    typealias Series = ReportMix.Series
    enum State: String {
        case elevated = "Unusually high", sustained = "Sustained high", accelerating = "Accelerating"
        case easing = "Easing", typical = "No flag", sparse = "Limited history", stale = "Older report"
        var high: Bool { self == .elevated || self == .sustained }
        var priority: Int {
            switch self {
            case .elevated, .sustained: 0
            case .accelerating: 1
            case .easing: 2
            case .typical: 3
            case .sparse, .stale: 4
            }
        }
    }

    struct Week: Identifiable {
        let date: Date
        let value: Double?
        let baseline: [Double]
        var id: Date { date }
        var median: Double? {
            guard baseline.count >= 12 else { return nil }
            return (baseline[(baseline.count - 1) / 2] + baseline[baseline.count / 2]) / 2
        }
        var rank: Double? {
            guard let value, median != nil else { return nil }
            return Double(baseline.filter { $0 < value }.count) / Double(baseline.count)
        }
        var high: Bool { (rank ?? 0) >= 0.9 }
    }

    let id: Series
    let weeks: [Week]
    let state: State
    var latest: Week { weeks[weeks.count - 1] }
    var source: String { id.regionalFeed?.region ?? "Kern wastewater" }

    static func supports(_ key: Series) -> Bool { key != .measles && key != .valleyFever }

    static func scan(_ data: [Series: [DailyPoint]], now: Date) -> [Self] {
        Series.allCases.compactMap { key in
            Self(key, points: data[key] ?? [], now: now)
        }.sorted { $0.state.priority < $1.state.priority }
    }

    init?(_ key: Series, points: [DailyPoint], now: Date) {
        guard Self.supports(key) else { return nil }
        let regional = key.isRegional
        let valid = points.filter { $0.date <= now && $0.value.isFinite && $0.value >= 0 &&
            (!regional || $0.value <= 100) }
        guard let end = valid.map(\.date).max() else { return nil }
        id = key
        var buckets: [Int: [DailyPoint]] = [:]
        for point in valid {
            let days = Int(end.timeIntervalSince(point.date) / 86400)
            guard days <= 171 * 7 + 6, !regional || days % 7 == 0 else { continue }
            buckets[days / 7, default: []].append(point)
        }
        // DailyPoint already averages sites per day. Require two observed days per wastewater week.
        let means = buckets.compactMapValues { rows -> Double? in
            guard regional || Set(rows.map(\.date)).count >= 2 else { return nil }
            return rows.reduce(0) { $0 + $1.value / Double(rows.count) }
        }
        let history = (0..<12).reversed().map { index in
            var baseline: [Double] = []
            for year in 1...3 {
                let center = index + 52 * year
                baseline += ((center - 4)...(center + 4)).compactMap { means[$0] }
            }
            return Week(date: SampleDay.offset(-7 * index, from: end), value: means[index],
                        baseline: baseline.sorted())
        }
        weeks = history
        let last = history[11], prior = history[10]
        if ReportAge(end, now: now).isOlder { state = .stale }
        else if let rank = last.rank {
            if last.high { state = prior.high ? .sustained : .elevated }
            else if prior.high, let a = prior.value, let b = last.value, b < a { state = .easing }
            else if rank >= 0.75, let a = history[9].value, let b = prior.value, let c = last.value,
                    b > a, c - b > b - a { state = .accelerating }
            else { state = .typical }
        } else { state = .sparse }
    }
}
