import Foundation
import SwiftData

@Model
final class MeaslesDay {
    @Attribute(.unique) var date: Date
    var detected: Bool

    var resultLabel: String { detected ? "Detected" : "No detection" }

    init(date: Date, detected: Bool) {
        self.date = date
        self.detected = detected
    }
}

struct CDCMeaslesClient {
    static let source = URL(string: "https://data.cdc.gov/d/akvg-8vrb")!
    static let endpoint = URL(string: "https://data.cdc.gov/resource/akvg-8vrb.json")!
    private static let limit = 50_000

    // The state's public submissions to NWSS include results from sites serving Kern.
    // Group at the source so only county-level, day-level results reach the device.
    static var query: URL {
        var url = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        url.queryItems = [
            URLQueryItem(name: "$select", value: "sample_collect_date,pcr_target_detect"),
            URLQueryItem(name: "$where", value: "state_territory='ca' AND county_fips LIKE '%06029%' AND source='State_Territory' AND pcr_target='mev_wt' AND pcr_target_detect IN ('yes','no')"),
            URLQueryItem(name: "$group", value: "sample_collect_date,pcr_target_detect"),
            URLQueryItem(name: "$order", value: "sample_collect_date DESC,pcr_target_detect"),
            URLQueryItem(name: "$limit", value: String(limit))
        ]
        return url.url!
    }

    static func fetch(session: URLSession) async throws -> [Date: Bool] {
        var request = URLRequest(url: query, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try decode(data)
    }

    static func bundledDays(bundle: Bundle = .main) throws -> [Date: Bool] {
        guard let url = bundle.url(forResource: "kern_measles_cdc", withExtension: "json") else {
            throw FeedError.missingSeed
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> [Date: Bool] {
        struct Row: Decodable {
            let sample_collect_date: String
            let pcr_target_detect: String
        }
        let rows = try JSONDecoder().decode([Row].self, from: data)
        guard !rows.isEmpty else { throw FeedError.noSamples }
        guard rows.count < limit else { throw FeedError.invalidData }
        var days: [Date: Bool] = [:]
        for row in rows {
            guard let date = SampleDay.parse(row.sample_collect_date),
                  ["yes", "no"].contains(row.pcr_target_detect) else { throw FeedError.invalidData }
            // A detection in any sample wins for that day. Unsampled dates stay absent.
            days[date] = days[date] == true || row.pcr_target_detect == "yes"
        }
        return days
    }

    @MainActor
    static func save(_ days: [Date: Bool], into context: ModelContext) throws {
        guard !days.isEmpty else { throw FeedError.noSamples }
        // Reconcile the complete dated snapshot, including revisions and withdrawals.
        try context.transaction {
            var remaining = days
            for record in try context.fetch(FetchDescriptor<MeaslesDay>()) {
                if let detected = remaining.removeValue(forKey: record.date) {
                    record.detected = detected
                } else {
                    context.delete(record)
                }
            }
            for (date, detected) in remaining { context.insert(MeaslesDay(date: date, detected: detected)) }
            try context.save()
        }
    }
}
