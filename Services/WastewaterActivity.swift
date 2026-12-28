import Foundation

// Site activity indices and raw PMMoV ratios have different units. Use the
// same weekly site median at all three scales, including Kern.
struct WastewaterActivity {
    enum Area: String, CaseIterable, Identifiable {
        case national, california, kern
        var id: Self { self }

        var query: URL {
            let filter = switch self {
            case .national: "1=1"
            case .california: "state_territory='California'"
            case .kern: "state_territory='California' and counties_served='Kern'"
            }
            var url = URLComponents(string: "https://data.cdc.gov/resource/atcp-73re.json")!
            url.queryItems = [
                URLQueryItem(name: "$select", value: "week_end,pathogen_target,median(site_wval::number) as activity"),
                URLQueryItem(name: "$where", value: filter + " and site_wval is not null"),
                URLQueryItem(name: "$group", value: "week_end,pathogen_target"),
                URLQueryItem(name: "$order", value: "week_end desc,pathogen_target"),
                URLQueryItem(name: "$limit", value: "168")
            ]
            return url.url!
        }

        func fetch(session: URLSession) async throws -> [Row] {
            let request = URLRequest(url: query, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode([Row].self, from: data)
        }
    }

    struct Row: Codable {
        let week_end: String
        let pathogen_target: String
        let activity: String
    }

    static let targets: [Pathogen: String] = [.covid19: "SARS-CoV-2", .influenzaA: "Influenza A virus", .rsv: "RSV"]
    static let bundled = Bundle.main.url(forResource: "cdc_activity", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? WastewaterActivity(data: $0) }

    private let values: [Pathogen: [Area: [Date: Double]]]

    init(data: Data) throws {
        let rows = try JSONDecoder().decode([String: [Row]].self, from: data)
        var values: [Pathogen: [Area: [Date: Double]]] = [:]
        for area in Area.allCases {
            for row in rows[area.rawValue] ?? [] {
                guard let pathogen = Self.targets.first(where: { $0.value == row.pathogen_target })?.key,
                      let date = SampleDay.parse(row.week_end),
                      let value = Double(row.activity), value.isFinite, value >= 0,
                      values[pathogen]?[area]?[date] == nil else { throw FeedError.invalidData }
                values[pathogen, default: [:]][area, default: [:]][date] = value
            }
            for pathogen in Self.targets.keys where values[pathogen]?[area] == nil { throw FeedError.noSamples }
        }
        self.values = values
    }

    func weeks(for pathogen: Pathogen, timeframe: Timeframe) -> [Date] {
        guard let series = values[pathogen], let end = series[.kern]?.keys.max() else { return [] }
        let range = timeframe.start(ending: end)...end
        return Set(series.values.flatMap(\.keys)).filter { range.contains($0) }.sorted()
    }

    func reading(_ pathogen: Pathogen, _ area: Area, _ date: Date) -> Double? {
        values[pathogen]?[area]?[date]
    }

    func canReplace(_ saved: Self) -> Bool {
        Self.targets.keys.allSatisfy { pathogen in
            Area.allCases.allSatisfy { area in
                (values[pathogen]?[area]?.keys.max() ?? .distantPast) >=
                    (saved.values[pathogen]?[area]?.keys.max() ?? .distantPast)
            }
        }
    }

    static func fetch(session: URLSession) async throws -> Data {
        async let kern = Area.kern.fetch(session: session)
        async let california = Area.california.fetch(session: session)
        async let national = Area.national.fetch(session: session)
        return try await JSONEncoder().encode(["kern": kern, "california": california, "national": national])
    }
}
