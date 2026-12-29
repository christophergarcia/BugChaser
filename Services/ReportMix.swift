import Foundation

/// Counts distinct report dates for each disease. Concentrations, test percentages
/// and Valley fever case totals have different units and never weight the slices.
struct ReportMix: Equatable, Sendable {
    enum Scope: Hashable, Sendable {
        case all, kern, regional, wastewater, site(String)

        var title: String {
            switch self {
            case .all: "All sources"
            case .kern: "Kern County"
            case .regional: "Regional labs"
            case .wastewater: "Wastewater"
            case .site(let name): name
            }
        }

        var showsDetections: Bool {
            switch self {
            case .wastewater, .site: true
            default: false
            }
        }
    }

    enum Period: String, CaseIterable, Sendable {
        case month = "30 days", quarter = "90 days", year = "1 year", all = "All history"

        fileprivate var timeframe: Timeframe? {
            switch self {
            case .month: .month
            case .quarter: .quarter
            case .year: .year
            case .all: nil
            }
        }
    }

    enum Series: String, CaseIterable, Identifiable, Sendable {
        case covid19, influenzaA, influenzaB, rsv, measles, valleyFever
        case norovirus, rhinovirusEnterovirus, hmpv, respiratoryAdenovirus, rotavirus, entericAdenovirus
        case norovirusGII, rhinovirus

        var id: Self { self }
        var name: String {
            switch self {
            case .covid19: Pathogen.covid19.name
            case .influenzaA: Pathogen.influenzaA.name
            case .influenzaB: Pathogen.influenzaB.name
            case .rsv: Pathogen.rsv.name
            case .measles: Pathogen.measles.name
            case .valleyFever: "Valley fever"
            case .norovirus: "Norovirus"
            case .rhinovirusEnterovirus: "Rhinovirus / enterovirus"
            case .hmpv: "HMPV"
            case .respiratoryAdenovirus: "Respiratory adenovirus"
            case .rotavirus: "Rotavirus"
            case .entericAdenovirus: "Enteric adenovirus"
            case .norovirusGII: Pathogen.norovirus.name
            case .rhinovirus: Pathogen.rhinovirus.name
            }
        }

        var regionalFeed: CDCRegionalFeed? { CDCRegionalFeed.allCases.first { $0.series == self } }
        var isRegional: Bool { regionalFeed != nil }

        fileprivate func included(in scope: Scope) -> Bool {
            switch scope {
            case .all: true
            case .kern: !isRegional
            case .regional: isRegional
            case .wastewater, .site: !isRegional && self != .valleyFever
            }
        }
    }

    struct Slice: Identifiable, Equatable, Sendable {
        var id: Series { series }
        let series: Series
        let count: Int
        let reportDays: Int
        let share: Double
        let latest: Date?
        let exampleOnly: Bool
        let detections: Int?
    }

    /// Read SwiftData properties only on the owning context, then keep plain values.
    struct Input: Equatable, Sendable {
        fileprivate struct Report: Equatable, Sendable {
            let series: Series
            let date: Date
            var site: String?
            var example = false
            var detected = false
        }

        fileprivate let reports: [Report]

        init(records: [SurveillanceRecord] = [], measlesDays: [MeaslesDay] = [],
             valleyReports: [ValleyFeverReport] = [], regionalWeeks: [RegionalWeek] = []) {
            var rows: [Report] = []
            rows.reserveCapacity(records.count + measlesDays.count + valleyReports.count + regionalWeeks.count)
            for row in records where row.county == "Kern" {
                let site = row.sewershed.trimmingCharacters(in: .whitespacesAndNewlines)
                let value = row.normalizedConcentration
                guard let pathogen = row.pathogen, value.isFinite, value >= 0, !site.isEmpty else { continue }
                // Regional norovirus and local norovirus GII are separate dashboard series.
                let canonicalSite = SamplingArea(label: site)?.rawValue ?? site
                rows.append(Report(series: pathogen.reportSeries, date: row.sampleDate, site: canonicalSite,
                                   example: row.isExample, detected: value > 0))
            }
            for day in measlesDays {
                rows.append(Report(series: .measles, date: day.date, detected: day.detected))
            }
            for report in valleyReports {
                guard let cases = report.cases, cases >= 0 else { continue }
                rows.append(Report(series: .valleyFever, date: report.cutoff))
            }
            for week in regionalWeeks {
                guard let feed = CDCRegionalFeed(rawValue: week.dataset), (0...100).contains(week.percent) else { continue }
                rows.append(Report(series: feed.series, date: week.date))
            }
            reports = rows
        }
    }

    let hidden: Set<Series>
    let scope: Scope
    let period: Period
    let detectionsOnly: Bool
    let sites: [String]
    let start: Date?
    let end: Date?
    let total: Int
    let slices: [Slice]

    init(input: Input, scope: Scope = .all, period: Period = .quarter, detectionsOnly: Bool = false,
         hidden: Set<Series> = []) {
        self.hidden = hidden
        self.scope = scope
        self.period = period
        let positiveOnly = detectionsOnly && scope.showsDetections
        self.detectionsOnly = positiveOnly
        var availableSites = Set<String>()
        var examples = Set<Series>()
        var days: [Series: [Date: Bool]] = [:]
        for row in input.reports where row.date.timeIntervalSinceReferenceDate.isFinite {
            if let site = row.site, !row.example { availableSites.insert(site) }
            guard !hidden.contains(row.series), row.series.included(in: scope) else { continue }
            if case .site(let name) = scope, row.site != name { continue }
            if row.example {
                examples.insert(row.series)
                continue
            }
            // Multiple sites on one UTC date count once. Any detection wins for that day.
            let date = SampleDay.calendar.startOfDay(for: row.date)
            if days[row.series]?[date] != true { days[row.series, default: [:]][date] = row.detected }
        }
        sites = availableSites.sorted()
        let dates = days.values.lazy.flatMap(\.keys)
        let latest = dates.max()
        let first = latest.flatMap { period.timeframe?.start(ending: $0) } ?? dates.min()
        start = first
        end = latest
        // Switching to detections changes sector weights, never the reporting window.
        let visible = days.mapValues { reports in
            var reportDays = 0, detections = 0
            var last: Date?
            for (date, detected) in reports where date >= (first ?? .distantPast) {
                reportDays += 1
                if detected { detections += 1 }
                last = max(last ?? date, date)
            }
            return (reportDays: reportDays, detections: detections, latest: last,
                    count: positiveOnly ? detections : reportDays)
        }
        let count = visible.values.reduce(0) { $0 + $1.count }
        total = count
        slices = Series.allCases.compactMap { series in
            guard !hidden.contains(series), series.included(in: scope) else { return nil }
            // The two optional local series only appear when measured. A site never
            // inherits test days or an illustrative series from the county aggregate.
            if case .site = scope, days[series] == nil { return nil }
            if (series == .norovirusGII || series == .rhinovirus), days[series] == nil { return nil }
            let reports = visible[series]
            let weight = reports?.count ?? 0
            let reportDays = reports?.reportDays ?? 0
            return Slice(series: series, count: weight, reportDays: reportDays,
                         share: count > 0 ? Double(weight) / Double(count) : 0,
                         latest: reports?.latest, exampleOnly: days[series] == nil && examples.contains(series),
                         detections: scope.showsDetections && reportDays > 0 ? reports?.detections : nil)
        }
    }

    /// Swift Charts angle selection uses the cumulative scale of the sector values.
    func slice(at angle: Double) -> Slice? {
        guard angle >= 0, angle < Double(total) else { return nil }
        var boundary = 0
        for slice in slices {
            boundary += slice.count
            if angle < Double(boundary) { return slice }
        }
        return nil
    }
}
