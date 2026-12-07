import Foundation
import SwiftData
import XCTest
@testable import KernVirusWatch

@MainActor
final class KernVirusWatchTests: XCTestCase {
    private let anchor = SampleDay.parse("2024-03-01")!

    private func store() throws -> ModelContainer {
        try ModelContainer(for: SurveillanceRecord.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private func twoWindows(old: Double, new: Double) -> [DailyPoint] {
        (0..<28).map { i in DailyPoint(date: SampleDay.offset(i - 27, from: anchor), value: i < 14 ? old : new) }
    }

    func testSeedCovers120CalendarDaysAndAllFourPathogens() throws {
        let samples = try SurveillanceDataService.decodeSeed()
        XCTAssertEqual(Set(samples.map(\.pathogen)), Set(Pathogen.allCases))
        XCTAssertEqual(Set(samples.map(\.id)).count, samples.count)
        XCTAssertTrue(samples.allSatisfy { $0.county == "Kern" && $0.normalizedConcentration.isFinite && $0.normalizedConcentration >= 0 })
        for pathogen in Pathogen.allCases {
            let rows = samples.filter { $0.pathogen == pathogen }
            let first = try XCTUnwrap(rows.map(\.sampleDate).min())
            let last = try XCTUnwrap(rows.map(\.sampleDate).max())
            XCTAssertEqual(last, SampleDay.offset(119, from: first))
            XCTAssertTrue(rows.allSatisfy { SampleDay.parse(SampleDay.iso($0.sampleDate)) == $0.sampleDate })
            XCTAssertTrue(rows.allSatisfy { $0.isExample == (pathogen == .influenzaB) })
        }
        XCTAssertNil(SampleDay.parse("2026-02-30"))
        XCTAssertNil(SampleDay.parse("2026-1-01"))
    }

    func testFirstLaunchSeedsOnlyAnEmptyDatabase() throws {
        let container = try store()
        let context = container.mainContext
        try SurveillanceDataService.seedIfEmpty(context)
        let records = try context.fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(records.count, try SurveillanceDataService.decodeSeed().count)
        let first = try XCTUnwrap(records.first)
        first.normalizedConcentration = 42
        try context.save()
        try SurveillanceDataService.seedIfEmpty(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SurveillanceRecord>()), records.count)
        XCTAssertEqual(first.normalizedConcentration, 42)
    }

    func testTrendDirectionsAndInclusiveBoundaries() throws {
        for (new, expected) in [(121.5, TrendDirection.rising), (78.5, .falling), (100, .steady),
                                (115, .steady), (85, .steady), (115.001, .rising), (84.999, .falling)] {
            let summary = TrendAnalyzer.summarize(twoWindows(old: 100, new: new).reversed())
            XCTAssertEqual(summary.direction, expected)
            XCTAssertEqual(try XCTUnwrap(summary.percentChange), new - 100, accuracy: 1e-7)
        }
    }

    func testMissingWindowAndZeroBaseline() {
        XCTAssertNil(TrendAnalyzer.summarize([]).direction)
        XCTAssertNil(TrendAnalyzer.summarize([DailyPoint(date: anchor, value: 3)]).direction)
        let rising = TrendAnalyzer.summarize(twoWindows(old: 0, new: 1))
        XCTAssertEqual(rising.direction, .rising)
        XCTAssertNil(rising.percentChange)
        let zero = TrendAnalyzer.summarize(twoWindows(old: 0, new: 0))
        XCTAssertEqual(zero.direction, .steady)
        XCTAssertEqual(zero.percentChange, 0)
        XCTAssertEqual(zero.activity, .low)
    }

    func testTrendUsesSampleMeansAndIgnoresGapsAndOlderDates() throws {
        let points = [DailyPoint(date: SampleDay.offset(-28, from: anchor), value: 1_000),
                      DailyPoint(date: SampleDay.offset(-27, from: anchor), value: 10),
                      DailyPoint(date: SampleDay.offset(-14, from: anchor), value: 30, sampleCount: 3),
                      DailyPoint(date: SampleDay.offset(-13, from: anchor), value: 20),
                      DailyPoint(date: anchor, value: 40)]
        let summary = TrendAnalyzer.summarize(points)
        XCTAssertEqual(try XCTUnwrap(summary.percentChange), 20, accuracy: 1e-8)
        XCTAssertEqual(summary.direction, .rising)
        XCTAssertEqual(summary.weekAverage, 40)
    }

    func testActivityPercentileBandsUseSevenDayAverage() {
        let historical = (0..<100).map { DailyPoint(date: SampleDay.offset(($0-101)*8, from: anchor), value: Double($0+1)) }
        for (level, value) in [(ActivityLevel.low, 10.0), (.moderate, 55.0), (.high, 84.0), (.veryHigh, 95.0)] {
            let latest = [DailyPoint(date: SampleDay.offset(-6, from: anchor), value: value*2),
                          DailyPoint(date: anchor, value: 0)]
            let summary = TrendAnalyzer.summarize(historical + latest)
            XCTAssertEqual(summary.weekAverage, value)
            XCTAssertEqual(summary.activity, level)
        }
    }

    func testInclusiveTimeframesAreAnchoredToLatestSample() {
        let points = (-420...1).map { DailyPoint(date: SampleDay.offset($0, from: anchor), value: Double($0+421)) }
        for (frame, length) in [(Timeframe.month, 30), (.quarter, 90), (.year, 366)] {
            let filtered = TrendAnalyzer.filter(points.reversed(), timeframe: frame, ending: anchor)
            XCTAssertEqual(filtered.count, length)
            XCTAssertEqual(filtered.first?.date, SampleDay.offset(1-length, from: anchor))
            XCTAssertEqual(filtered.last?.date, anchor)
        }
    }

    func testUpsertUpdatesDuplicateIDsInBatchAndAcrossSaves() throws {
        let container = try store()
        func sample(_ concentration: Double, site: String = "Bakersfield") -> Sample {
            Sample(pathogen: .rsv, sampleDate: anchor, normalizedConcentration: concentration, sewershed: site)
        }
        try SurveillanceDataService.upsert([sample(1), sample(2), sample(5, site: "West")], into: container.mainContext)
        try SurveillanceDataService.upsert([sample(7)], into: container.mainContext)
        let records = try ModelContext(container).fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.first { $0.sewershed == "Bakersfield" }?.normalizedConcentration, 7)
        XCTAssertEqual(PathogenSeries(.rsv, records: records).points.first?.value, 6)
    }

    func testObservedFluBReplacesExampleInChartsAndCalculations() throws {
        let container = try store()
        try SurveillanceDataService.seedIfEmpty(container.mainContext)
        let measured = Sample(pathogen: .influenzaB, sampleDate: anchor, normalizedConcentration: 0.004, sewershed: "East")
        try SurveillanceDataService.upsert([measured], into: container.mainContext)
        let series = PathogenSeries(.influenzaB, records: try container.mainContext.fetch(FetchDescriptor<SurveillanceRecord>()))
        XCTAssertFalse(series.isExample)
        XCTAssertEqual(series.points, [DailyPoint(date: anchor, value: 0.004)])
        XCTAssertNil(series.summary.direction)
    }

    private func client(mode: String) -> CDPHClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PortalStub.self]
        config.httpAdditionalHeaders = ["X-Response-Mode": mode]
        return CDPHClient(session: URLSession(configuration: config), pageSize: 2)
    }

    func testPagedRefreshNormalizesAndMergesSiteDays() async throws {
        let container = try store()
        let suite = "WatchTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = SurveillanceDataService(defaults: defaults, client: client(mode: "success"))
        try await service.refresh(into: container.mainContext)
        let rows = try container.mainContext.fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.pathogen == .covid19 }?.normalizedConcentration, 0.2)
        XCTAssertEqual(rows.first { $0.pathogen == .influenzaB }?.normalizedConcentration, 0.02)
        XCTAssertEqual(rows.first { $0.pathogen == .influenzaB }?.isExample, false)
        XCTAssertNotNil(service.lastSyncedDate)
        XCTAssertEqual(SurveillanceDataService(defaults: defaults).lastSyncedDate, service.lastSyncedDate)
        XCTAssertFalse(service.isRefreshing)
    }

    func testFailureOnSecondPagePreservesCachedRowsAndLastSync() async throws {
        let container = try store()
        try SurveillanceDataService.seedIfEmpty(container.mainContext)
        let descriptor = FetchDescriptor<SurveillanceRecord>()
        let before = try container.mainContext.fetch(descriptor)
        let values = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0.normalizedConcentration) })
        let suite = "WatchTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(anchor, forKey: "lastSyncedDate")
        let service = SurveillanceDataService(defaults: defaults, client: client(mode: "fail"))
        do { try await service.refresh(into: container.mainContext); XCTFail("Expected network failure") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        let after = try ModelContext(container).fetch(descriptor)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: after.map { ($0.id, $0.normalizedConcentration) }), values)
        XCTAssertEqual(defaults.object(forKey: "lastSyncedDate") as? Date, anchor)
        XCTAssertEqual(service.lastSyncedDate, anchor)
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertFalse(service.isRefreshing)
    }
}

// The fixture checks the outgoing Kern filter, advances pages, and returns the real portal schema.
private final class PortalStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.contains(URLQueryItem(name: "filters", value: #"{"county_treatmentplant":"Kern"}"#)),
              items.contains(URLQueryItem(name: "resource_id", value: CDPHClient.resourceID)),
              let offset = items.first(where: { $0.name == "offset" })?.value.flatMap(Int.init) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
        }
        if offset > 0 && request.value(forHTTPHeaderField: "X-Response-Mode") == "fail" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
        }
        func row(_ id: Int, _ target: String, _ concentration: Any, county: String = "Kern") -> [String: Any] {
            ["_id": id, "pcr_target": target, "pcr_target_avg_conc": concentration,
             "county_treatmentplant": county, "sample_collect_date": "2024-03-01T00:00:00",
             "label_name": "Bakersfield", "pcr_target_units": "copies/L wastewater",
             "hum_frac_mic_conc": 1000, "hum_frac_mic_unit": "copies/L wastewater",
             "hum_frac_target_mic": "pepper mild mottle virus"]
        }
        let source = [row(1,"sars-cov-2",100), row(2,"sars-cov-2","300"), row(3,"flubv",20),
                      row(4,"fluav h5",96), row(5,"rsv",210,county: "Kings"),
                      row(6,"fluav",503).merging(["quality_flag": "yes"]) { _, rhs in rhs }]
        let page = Array(source.dropFirst(offset).prefix(2))
        let body: [String: Any] = ["success": true, "result": ["total": source.count, "records": page]]
        do {
            let data = try JSONSerialization.data(withJSONObject: body)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
