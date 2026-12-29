import Foundation
import SwiftData

// Laboratory positivity has a different geography and denominator from local wastewater.
@Model
final class RegionalWeek {
    @Attribute(.unique) var id: String
    var dataset: String
    var date: Date
    var percent: Double

    init(feed: CDCRegionalFeed, date: Date, percent: Double) {
        id = "\(feed.rawValue)_\(SampleDay.iso(date))"
        dataset = feed.rawValue
        self.date = date
        self.percent = percent
    }

    var formattedPercent: String {
        (percent / 100).formatted(.percent.precision(.fractionLength(2)))
    }
}

enum CDCRegionalFeed: String, CaseIterable, Identifiable, Sendable {
    // Keep original storage keys stable. Several pathogens share each CDC table.
    case norovirus = "yewv-3x24"
    case rhinovirusEnterovirus = "rgnm-fkqb"
    case hmpv = "rgnm-fkqb_hmpv"
    case respiratoryAdenovirus = "rgnm-fkqb_adenovirus"
    case rotavirus = "yewv-3x24_rotavirus"
    case entericAdenovirus = "yewv-3x24_adenovirus"

    var id: Self { self }
    var series: ReportMix.Series {
        switch self {
        case .norovirus: .norovirus
        case .rhinovirusEnterovirus: .rhinovirusEnterovirus
        case .hmpv: .hmpv
        case .respiratoryAdenovirus: .respiratoryAdenovirus
        case .rotavirus: .rotavirus
        case .entericAdenovirus: .entericAdenovirus
        }
    }

    var name: String { series.name }
    var isEnteric: Bool {
        switch self {
        case .norovirus, .rotavirus, .entericAdenovirus: true
        case .rhinovirusEnterovirus, .hmpv, .respiratoryAdenovirus: false
        }
    }

    var pathogen: String {
        switch self {
        case .norovirus: "Norovirus"
        case .rhinovirusEnterovirus: "RV/EV"
        case .hmpv: "HMPV"
        case .respiratoryAdenovirus: "Adenovirus"
        case .rotavirus: "Rotavirus"
        case .entericAdenovirus: "Enteric_Adenovirus"
        }
    }

    var region: String { isEnteric ? "Western U.S." : "HHS Region 9" }
    var measure: String { isEnteric ? "3-week average" : "Weekly positivity" }
    var syncKey: String { "cdcRegionalSync_\(rawValue)" }
    private var table: String { isEnteric ? "yewv-3x24" : "rgnm-fkqb" }
    var source: URL { URL(string: "https://data.cdc.gov/d/\(table)")! }
    private var level: String { isEnteric ? "WEST" : "Region 9" }
    private var field: String { isEnteric ? "percent_positive_3wma" : "percent_pos" }

    var query: URL {
        var url = URLComponents(string: "https://data.cdc.gov/resource/\(table).json")!
        url.queryItems = [
            URLQueryItem(name: "pathogen", value: pathogen),
            URLQueryItem(name: "level", value: level),
            URLQueryItem(name: "$select", value: "mmwrweek_end,level,pathogen,\(field)"),
            URLQueryItem(name: "$order", value: "mmwrweek_end desc"),
            URLQueryItem(name: "$limit", value: "209")
        ]
        return url.url!
    }

    func fetch(session: URLSession) async throws -> [Date: Double] {
        let request = URLRequest(url: query, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try decode(data)
    }

    func bundledWeeks(bundle: Bundle = .main) throws -> [Date: Double] {
        guard let url = bundle.url(forResource: "cdc_\(rawValue)", withExtension: "json") else {
            throw FeedError.missingSeed
        }
        return try decode(Data(contentsOf: url))
    }

    func decode(_ data: Data) throws -> [Date: Double] {
        // Socrata encodes both percent columns as strings and omits null fields.
        struct Row: Decodable {
            let pathogen: String
            let level: String
            let mmwrweek_end: String
            let percent_positive_3wma: String?
            let percent_pos: String?
        }
        let rows = try JSONDecoder().decode([Row].self, from: data)
        var weeks: [Date: Double] = [:]
        for row in rows {
            guard row.pathogen == pathogen, row.level == level,
                  let date = SampleDay.parse(String(row.mmwrweek_end.prefix(10))) else { throw FeedError.invalidData }
            let percent = isEnteric ? row.percent_positive_3wma : row.percent_pos
            guard let text = percent, !["", "*", "."].contains(text) else { continue }
            guard let value = Double(text), (0...100).contains(value), weeks[date] == nil else {
                throw FeedError.invalidData
            }
            weeks[date] = value
        }
        guard !weeks.isEmpty else { throw FeedError.noSamples }
        return weeks
    }

    func descriptor() -> FetchDescriptor<RegionalWeek> {
        let dataset = rawValue
        return FetchDescriptor(predicate: #Predicate { $0.dataset == dataset }, sortBy: [SortDescriptor(\.date)])
    }

    @MainActor
    func save(_ weeks: [Date: Double], into context: ModelContext) throws {
        guard !weeks.isEmpty else { throw FeedError.noSamples }
        try context.transaction {
            var incoming = weeks
            let stored = try context.fetch(descriptor())
            // Never let an older snapshot roll back a more recent report.
            if let last = stored.last, let newest = weeks.keys.max(), newest < last.date {
                throw FeedError.invalidData
            }
            for week in stored {
                if let revision = incoming.removeValue(forKey: week.date) {
                    week.percent = revision
                } else {
                    context.delete(week)
                }
            }
            for (date, percent) in incoming {
                context.insert(RegionalWeek(feed: self, date: date, percent: percent))
            }
            try context.save()
        }
    }
}
