import Foundation
import SwiftData

@MainActor
struct FunctionalFuzz {
    private let seed: UInt64
    private var random: SeededRandom
    private var index = 0

    init(seed: UInt64) {
        self.seed = seed
        random = SeededRandom(seed)
    }

    mutating func run() {
        print("Bug Chaser fuzz seed \(seed)")
        fflush(stdout)
        do {
            for _ in 0..<100 {
                for _ in 0..<25 { try calendar() }
                for _ in 0..<55 { try chart() }
                for _ in 0..<19 { try averages() }
                try grouping()
            }
            try revisions()
            for _ in 0..<100 { try reportMix() }
            for _ in 0..<100 { try firstSync() }
            for _ in 0..<90_000 { try history() }
        } catch {
            print("error: case \(index), \(error). Replay with Tests/prebuild.sh \(seed)")
            exit(1)
        }
        print("Bug Chaser passed \(index) randomized cases (seed \(seed))")
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private func check(_ passed: Bool, _ detail: @autoclosure () -> String) throws {
        if !passed { throw Failure(description: detail()) }
    }

    // Simulate four launches, each with a different subset of reachable feeds.
    private mutating func firstSync() throws {
        index += 1
        let feeds = CDCRegionalFeed.allCases
        var pending = Set(0..<(3 + feeds.count))
        var dates = [Int: Date]()
        for launch in 0...3 {
            let regional = Dictionary(uniqueKeysWithValues: feeds.enumerated().compactMap { i, feed in
                dates[i + 3].map { (feed, $0) }
            })
            let plan = SurveillanceDataService.RefreshPlan(wastewater: dates[0], measles: dates[1],
                                                          valleyFever: dates[2], regional: regional)
            let flags = [plan.wastewater, plan.measles, plan.valleyFever] + feeds.map(plan.regional.contains)
            try check(Set(flags.indices.filter { flags[$0] }) == pending && plan.isEmpty == pending.isEmpty,
                      "first sync launch=\(launch), dates=\(dates), requested=\(flags)")
            for feed in pending.sorted() where random.int(0...1) == 1 {
                dates[feed] = Date(timeIntervalSince1970: Double(random.int(0...2_000_000_000)))
                pending.remove(feed)
            }
        }
    }

    // Exercise UTC day boundaries independently of the user's time zone and calendar.
    private mutating func history() throws {
        index += 1
        let now = Date(timeIntervalSince1970: Double(random.int(10_000...30_000) * 86400))
        let age = random.int(-5...65)
        let latest = now.addingTimeInterval(Double(-age * 86400))
        let monthly = random.int(0...1) == 1
        let state = ReportAge(latest, monthly: monthly, now: now)
        try check(state.days == age && state.isOlder == (age > (monthly ? 45 : 14)),
                  "age=\(age) monthly=\(monthly) now=\(now)")
        let distance = random.int(360...368)
        let value = Double(random.int(0...100))
        let rows = [DailyPoint(date: latest.addingTimeInterval(Double(-distance * 86400)), value: value),
                    DailyPoint(date: latest, value: 35)]
        let result = YearComparison(rows, measure: .positivity)
        try check(result?.recent.value == 35 && result?.prior?.value == (distance == 364 ? value : nil),
                  "weekly rows=\(rows)")
    }

    private mutating func calendar() throws {
        index += 1
        let day = random.int(-40_000...55_000)
        let seconds = random.pick([0, 1, 86_399, random.int(0...86_399)])
        let instant = Date(timeIntervalSince1970: Double(day * 86_400 + seconds))
        let offset = random.int(-370...370)
        let expected = Date(timeIntervalSince1970: Double((day + offset) * 86_400))
        let text = SampleDay.iso(instant)
        let malformed = random.pick([text + "Z", String(text.dropLast()), text.prefix(8) + "32", text.prefix(5) + "13-01"])
        try check(SampleDay.parse(text)?.timeIntervalSince1970 == Double(day * 86_400)
                  && SampleDay.offset(offset, from: instant) == expected && SampleDay.parse(malformed) == nil,
                  "day=\(day) seconds=\(seconds) offset=\(offset) text=\(text) malformed=\(malformed)")
    }

    private mutating func chart() throws {
        index += 1
        // A leap day in the interval adds a day to the 1Y window.
        let (end, yearLength) = random.pick([(1_709_164_800, 366), (1_740_700_800, 366), (1_704_067_200, 365)])
        let anchor = Date(timeIntervalSince1970: Double(end))
        let frame = random.pick(Timeframe.allCases)
        let length = frame == .month ? 30 : frame == .quarter ? 90 : yearLength
        let offsets = [1, 0, -1, -length, 1 - length, random.int(-420...20), random.int(-420...20)]
            .shuffled(using: &random).prefix(random.int(0...7))
        func point(_ day: Int) -> DailyPoint {
            DailyPoint(date: anchor.addingTimeInterval(Double(day * 86_400)), value: Double(day + 420))
        }
        let visible = TrendAnalyzer.filter(offsets.map(point), timeframe: frame, ending: anchor)
        let expected = offsets.sorted().filter { $0 > -length && $0 <= 0 }
        let shape = TrendAnalyzer.sparkline(visible, start: frame.start(ending: anchor), end: anchor)
        try check(shape.count == expected.count && zip(shape, expected).allSatisfy { position, day in
            let fraction = Double(day + length - 1) / Double(length - 1)
            return position.x == fraction && (0...1).contains(position.y)
                && (position.y == 0) == (day == expected.last)
        }, "sparkline frame=\(frame) end=\(end) expected=\(expected) shape=\(shape)")
        // Half-day steps deliberately land on selection ties.
        let halfDay = random.int(-2 * length...2)
        let target = anchor.addingTimeInterval(Double(halfDay * 43_200))
        let nearest = visible.nearest(to: target, by: \.date)
        let selected = expected.last { 2 * $0 <= halfDay }
        let next = expected.first { 2 * $0 > halfDay }
        let choice: Int?
        if let selected, let next {
            choice = halfDay - 2 * selected <= 2 * next - halfDay ? selected : next
        } else {
            choice = selected ?? next
        }
        try check(visible == expected.map(point) && nearest == choice.map(point),
                  "chart end=\(end) frame=\(frame) offsets=\(offsets) halfDay=\(halfDay) visible=\(visible) nearest=\(String(describing: nearest))")
    }

    private mutating func averages() throws {
        index += 1
        var points: [DailyPoint] = []
        var week: [Double] = [], recent: [Double] = [], prior: [Double] = []
        for age in [0, 1, 6, 7, 13, 14, 20, 27, 28] {
            let count = random.int(0...4)
            guard count > 0 || age == 0 else { continue }
            let value = Double(random.pick([0, 85, 100, 115, random.int(0...500)]))
            points.append(DailyPoint(date: Date(timeIntervalSince1970: Double(-age * 86_400)), value: value, sampleCount: max(count, 1)))
            let repeated = Array(repeating: value, count: max(count, 1))
            if age < 7 { week += repeated }
            if age < 14 { recent += repeated }
            if (14..<28).contains(age) { prior += repeated }
        }
        points.shuffle(using: &random)
        let summary = TrendAnalyzer.summarize(points)
        // Compare integer cross-products instead of rounding a computed percent.
        let a = Int(recent.reduce(0,+)) * prior.count
        let b = Int(prior.reduce(0,+)) * recent.count
        let direction: TrendDirection? = prior.isEmpty ? nil :
            (100 * a > 115 * b ? .rising : 100 * a < 85 * b ? .falling : .steady)
        let change: Double? = b > 0 ? Double(100 * (a - b)) / Double(b) : (a == 0 && !prior.isEmpty ? 0 : nil)
        let matches = change.map { abs($0 - (summary.percentChange ?? .nan)) < 1e-8 } ?? (summary.percentChange == nil)
        try check(matches && summary.direction == direction && summary.weekAverage == week.reduce(0,+) / Double(week.count),
                  "windows=\(points) summary=\(summary)")
    }

    private mutating func grouping() throws {
        index += 1
        let series = random.pick(Pathogen.allCases)
        var rows: [SurveillanceRecord] = []
        var groups: [Int: [Double]] = [:]
        var hasObserved = false
        for i in 0..<random.int(0...14) {
            let day = random.int(-3...3)
            let timestamp = Date(timeIntervalSince1970: Double(day * 86_400 + random.int(0...86_399)))
            let value = Double(random.int(0...500))
            let kind = random.pick([series, random.pick(Pathogen.allCases)])
            let county = random.pick(["Kern", "Other"])
            let example = random.int(0...1) == 0
            rows.append(SurveillanceRecord(Sample(pathogen: kind, sampleDate: timestamp, normalizedConcentration: value,
                                                  sewershed: "Site \(i)", county: county, isExample: example)))
            guard kind == series, county == "Kern" else { continue }
            if !example && !hasObserved { groups.removeAll(); hasObserved = true }
            if !example || !hasObserved { groups[day, default: []].append(value) }
        }
        let actual = PathogenSeries(series, records: rows)
        let expected = groups.keys.sorted().map { day in
            let values = groups[day]!
            return DailyPoint(date: Date(timeIntervalSince1970: Double(day * 86_400)),
                              value: values.reduce(0,+) / Double(values.count), sampleCount: values.count)
        }
        try check(actual.points == expected && actual.isExample == (!groups.isEmpty && !hasObserved),
                  "grouping series=\(series) groups=\(groups) points=\(actual.points)")
    }

    // Keep the last real day fixed so the oracle can use integer ages, including
    // the leap day on the way back from March 1, 2024.
    private mutating func reportMix() throws {
        index += 1
        let anchor = SampleDay.parse("2024-03-01")!
        let period = random.pick(ReportMix.Period.allCases)
        let length: Int
        switch period {
        case .month: length = 30
        case .quarter: length = 90
        case .year: length = 366
        case .all: length = .max
        }
        let scope: ReportMix.Scope = random.pick([.wastewater, .site("East")])
        let series: [Pathogen] = [.covid19, .influenzaA, .influenzaB, .rsv]
        var reports = Set<Int>(), detections = Set<Int>()
        var rows: [SurveillanceRecord] = []
        for i in 0..<random.int(1...24) {
            let age = i == 0 ? 0 : random.pick([0, 1, 29, 30, 89, 90, 365, 366, random.int(0...420)])
            let kind = random.int(0...3)
            let site = i == 0 ? "East" : random.pick(["East", "West"])
            let example = i > 0 && random.int(0...3) == 0
            let detected = random.int(0...1) == 1
            rows.append(SurveillanceRecord(Sample(pathogen: series[kind],
                                                  sampleDate: anchor.addingTimeInterval(Double(-age * 86_400)),
                                                  normalizedConcentration: detected ? 1 : 0,
                                                  sewershed: site, isExample: example)))
            guard !example, age < length, scope == .wastewater || site == "East" else { continue }
            let key = age * series.count + kind
            reports.insert(key)
            if detected { detections.insert(key) }
        }
        rows.shuffle(using: &random)
        let input = ReportMix.Input(records: rows)
        let position = random.int(0...(reports.count - 1))
        let fraction = Double(random.int(0...99)) / 100
        for detectedOnly in [false, true] {
            let mix = ReportMix(input: input, scope: scope, period: period, detectionsOnly: detectedOnly)
            let sectors = (detectedOnly ? detections : reports).map { $0 % series.count }.sorted()
            let detail = "scope=\(scope) period=\(period) detectedOnly=\(detectedOnly) reports=\(reports) detections=\(detections)"
            try check(mix.total == sectors.count && mix.end == anchor &&
                      mix.slices.reduce(0) { $0 + $1.reportDays } == reports.count, "mix totals \(detail) got=\(mix)")
            if sectors.isEmpty {
                try check(mix.slice(at: 0) == nil && mix.slices.allSatisfy { $0.share == 0 }, "empty mix \(detail)")
                continue
            }
            let offset = position % sectors.count
            let selected = mix.slice(at: Double(offset) + fraction)
            let expected = sectors[offset]
            let reported = reports.filter { $0 % series.count == expected }.count
            let positive = detections.filter { $0 % series.count == expected }.count
            let count = detectedOnly ? positive : reported
            try check(selected?.series.rawValue == series[expected].rawValue && selected?.reportDays == reported &&
                      selected?.count == count && selected?.share == Double(count) / Double(sectors.count) &&
                      selected?.detections == positive, "mix \(detail) offset=\(offset) fraction=\(fraction) got=\(mix)")
        }
    }

    private mutating func revisions() throws {
        let store = try ModelContainer(for: RegionalWeek.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        var model: [CDCRegionalFeed: [Date: Double]] = [:]
        for _ in 0..<25 {
            index += 1
            let feed = random.pick(CDCRegionalFeed.allCases)
            let latest = model[feed]?.keys.max() ?? Date(timeIntervalSince1970: 0)
            let newDate = latest.addingTimeInterval(Double(random.int(-1...2) * 604_800))
            var batch: [Date: Double] = [:]
            for i in 0..<random.int(0...4) {
                batch[newDate.addingTimeInterval(Double(-i * 604_800))] = Double(random.int(0...10_000)) / 100
            }
            let stale = model[feed] != nil && newDate < latest
            var rejected = false
            do { try feed.save(batch, into: store.mainContext) }
            catch FeedError.noSamples where batch.isEmpty { rejected = true }
            catch FeedError.invalidData where stale { rejected = true }
            catch { throw Failure(description: "feed=\(feed) batch=\(batch) latest=\(latest) error=\(error)") }
            try check(rejected == (batch.isEmpty || stale), "invalid save feed=\(feed) batch=\(batch) latest=\(latest)")
            if !rejected { model[feed] = batch }
            let fresh = ModelContext(store)
            for key in CDCRegionalFeed.allCases {
                let rows = try fresh.fetch(key.descriptor())
                let expected = model[key] ?? [:]
                try check(rows.map(\.date) == expected.keys.sorted() && rows.allSatisfy { expected[$0.date] == $0.percent },
                          "restoring \(key) after feed=\(feed) batch=\(batch) expected=\(expected)")
            }
        }
    }
}
