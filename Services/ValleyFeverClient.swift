import Foundation
import SwiftData

struct ValleyFeverPeriod: Equatable {
    let cutoff: Date
    let cases: Int?
}

@Model
final class ValleyFeverReport {
    @Attribute(.unique) var cutoff: Date
    var cases: Int?

    init(_ period: ValleyFeverPeriod) {
        cutoff = period.cutoff
        cases = period.cases
    }

    // For month-end reports, compare through the end of the same month even in leap years.
    func priorYear(in reports: [ValleyFeverReport]) -> ValleyFeverReport? {
        let calendar = SampleDay.calendar
        guard var expected = calendar.date(byAdding: .year, value: -1, to: cutoff) else { return nil }
        if calendar.component(.day, from: SampleDay.offset(1, from: cutoff)) == 1,
           let month = calendar.dateInterval(of: .month, for: expected) {
            expected = SampleDay.offset(-1, from: month.end)
        }
        return reports.first { $0.cutoff == expected }
    }

    func change(from previous: ValleyFeverReport) -> Double? {
        guard let cases, let baseline = previous.cases, baseline > 0 else { return nil }
        return Double(cases - baseline) / Double(baseline)
    }
}

enum ValleyFeverClient {
    static let resourceID = "6f3d7bf5-1993-4bed-b466-9c7729a9021c"
    static let source = URL(string: "https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/ValleyFeverProvisionalDashboard.aspx")!

    private struct Envelope: Decodable {
        let success: Bool
        let result: Page?
    }
    private struct Page: Decodable {
        let total: Int
        let records: [Row]
    }
    private struct Row: Decodable {
        let DISEASE_NAME: String
        let LOCATION: String
        let LOCATION_LEVEL: String
        let METRIC_NAME: String
        let DATE_TYPE: String?
        let DATE: String?
        let STRAT_ID: String?
        let STRAT_VALUE: String?
        let METRIC_VALUE: String?
        let DATA_ANNOTATION: String?
    }

    static func fetch(session: URLSession) async throws -> [ValleyFeverPeriod] {
        var url = URLComponents(url: CDPHClient.endpoint, resolvingAgainstBaseURL: false)!
        url.queryItems = [
            URLQueryItem(name: "resource_id", value: resourceID),
            URLQueryItem(name: "filters", value: #"{"LOCATION":"KERN","METRIC_NAME":"N_CASES_PRELIMINARY"}"#),
            URLQueryItem(name: "limit", value: "100")
        ]
        var request = URLRequest(url: url.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FeedError.unavailable
        }
        return try decode(data)
    }

    static func bundledReports(bundle: Bundle = .main) throws -> [ValleyFeverPeriod] {
        guard let url = bundle.url(forResource: "kern_valley_fever", withExtension: "json") else {
            throw FeedError.missingSeed
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> [ValleyFeverPeriod] {
        let response = try JSONDecoder().decode(Envelope.self, from: data)
        guard response.success, let page = response.result else { throw FeedError.unavailable }
        guard page.records.count == page.total else { throw FeedError.invalidData }
        var reports: [ValleyFeverPeriod] = []
        for row in page.records where row.DISEASE_NAME == "COCCIDIOIDOMYCOSIS" &&
            row.LOCATION == "KERN" && row.LOCATION_LEVEL == "LHJ" &&
            row.METRIC_NAME == "N_CASES_PRELIMINARY" && row.DATE_TYPE == "YTD" && row.STRAT_ID == "YEAR" {
            let parts = (row.DATE ?? "").split(separator: "/")
            guard parts.count == 3, String(parts[2]) == row.STRAT_VALUE,
                  let cutoff = SampleDay.parse("\(parts[2])-\(parts[0])-\(parts[1])") else {
                throw FeedError.invalidData
            }
            let count: Int?
            if let text = row.METRIC_VALUE {
                guard let value = Int(text), value >= 0 else { throw FeedError.invalidData }
                count = value
            } else {
                // CDPH can suppress a jurisdiction's count and attach a data annotation.
                guard row.DATA_ANNOTATION != nil else { throw FeedError.invalidData }
                count = nil
            }
            reports.append(ValleyFeverPeriod(cutoff: cutoff, cases: count))
        }
        guard !reports.isEmpty, Set(reports.map(\.cutoff)).count == reports.count else { throw FeedError.invalidData }
        return reports
    }

    @MainActor
    static func save(_ reports: [ValleyFeverPeriod], into context: ModelContext) throws {
        // CDPH publishes a complete comparison table and can revise or withdraw a period.
        guard !reports.isEmpty else { throw FeedError.invalidData }
        try context.transaction {
            var existing = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<ValleyFeverReport>()).map { ($0.cutoff, $0) })
            for period in reports {
                if let row = existing.removeValue(forKey: period.cutoff) { row.cases = period.cases }
                else { context.insert(ValleyFeverReport(period)) }
            }
            for row in existing.values { context.delete(row) }
            try context.save()
        }
    }
}
