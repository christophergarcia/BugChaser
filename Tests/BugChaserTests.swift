import Foundation
import SwiftData
import XCTest
@testable import BugChaser

@MainActor
final class BugChaserTests: XCTestCase {
    private let anchor = SampleDay.parse("2024-03-01")!

    private func store() throws -> ModelContainer {
        try ModelContainer(for: SurveillanceRecord.self, MeaslesDay.self, ValleyFeverReport.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private func twoWindows(old: Double, new: Double) -> [DailyPoint] {
        (0..<28).map { i in DailyPoint(date: SampleDay.offset(i - 27, from: anchor), value: i < 14 ? old : new) }
    }

    func testSeedCovers120CalendarDaysForBundledPathogens() throws {
        let samples = try SurveillanceDataService.decodeSeed()
        let bundled: Set<Pathogen> = [.covid19, .influenzaA, .influenzaB, .rsv]
        XCTAssertEqual(Set(samples.map(\.pathogen)), bundled)
        XCTAssertEqual(Set(samples.map(\.id)).count, samples.count)
        XCTAssertTrue(samples.allSatisfy { $0.county == "Kern" && $0.normalizedConcentration.isFinite && $0.normalizedConcentration >= 0 })
        for pathogen in bundled {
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

    func testMeaslesAppearsFirstWithoutAnInferredActivityLevel() throws {
        let records = try SurveillanceDataService.decodeSeed().map(SurveillanceRecord.init)
        let series = PathogenSeries(.measles, records: records)
        XCTAssertEqual(Pathogen.allCases.first, .measles)
        XCTAssertTrue(series.points.isEmpty)
        XCTAssertFalse(series.isExample)
        XCTAssertNil(series.summary.activity)
        XCTAssertNil(series.summary.direction)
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

    func testUpgradeSeedsCDCHistoryAlongsideExistingCDPHRecords() throws {
        let container = try store()
        let context = container.mainContext
        let existing = Sample(pathogen: .rsv, sampleDate: anchor, normalizedConcentration: 2, sewershed: "East")
        try SurveillanceDataService.upsert([existing], into: context)
        try SurveillanceDataService.seedIfEmpty(context)
        let days = try context.fetch(FetchDescriptor<MeaslesDay>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(days.last?.date, SampleDay.parse("2026-11-17"))
        XCTAssertEqual(days.last?.detected, false)
        XCTAssertEqual(days.last(where: \.detected)?.date, SampleDay.parse("2026-10-27"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SurveillanceRecord>()), 1)
        try SurveillanceDataService.seedIfEmpty(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MeaslesDay>()), days.count)
    }

    func testCDCDetectionAggregationAndRevisions() throws {
        let mixed = Data(#"[{"sample_collect_date":"2024-03-01","pcr_target_detect":"yes"},{"sample_collect_date":"2024-03-01","pcr_target_detect":"no"}]"#.utf8)
        XCTAssertEqual(try CDCMeaslesClient.decode(mixed), [anchor: true])
        let invalid = Data(#"[{"sample_collect_date":"2024-03-01","pcr_target_detect":"unknown"}]"#.utf8)
        XCTAssertThrowsError(try CDCMeaslesClient.decode(invalid))
        XCTAssertThrowsError(try CDCMeaslesClient.decode(Data("[]".utf8)))
        let container = try store()
        try CDCMeaslesClient.save([anchor: true, SampleDay.offset(-1, from: anchor): false], into: container.mainContext)
        try CDCMeaslesClient.save([anchor: false], into: container.mainContext)
        let days = try ModelContext(container).fetch(FetchDescriptor<MeaslesDay>())
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days.first?.detected, false)
    }

    func testCDCFailurePreservesDatedCacheAndAllowsCDPHRefresh() async throws {
        let container = try store()
        let context = container.mainContext
        try CDCMeaslesClient.save([anchor: true], into: context)
        let suite = "WatchTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(anchor, forKey: "cdcMeaslesLastSyncedDate")
        let service = SurveillanceDataService(defaults: defaults, client: client(mode: "cdcUnavailable"))
        do { try await service.refresh(into: context); XCTFail("Expected CDC refresh to fail") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertNotNil(service.lastSyncedDate)
        XCTAssertEqual(service.measlesSyncedDate, anchor)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MeaslesDay>()).first?.detected, true)
    }

    func testBundledValleyFeverMatchesReportingCutoffs() throws {
        let reports = try ValleyFeverClient.bundledReports().map(ValleyFeverReport.init)
        let latest = try XCTUnwrap(reports.max(by: { $0.cutoff < $1.cutoff }))
        XCTAssertEqual(latest.cutoff, SampleDay.parse("2026-10-31"))
        XCTAssertEqual(latest.cases, 2481)
        let prior = try XCTUnwrap(latest.priorYear(in: reports))
        XCTAssertEqual(prior.cases, 2605)
        XCTAssertEqual(try XCTUnwrap(latest.change(from: prior)), -124.0 / 2605, accuracy: 0.000001)
        let differentPeriod = ValleyFeverReport(.init(cutoff: SampleDay.parse("2025-09-30")!, cases: 100))
        XCTAssertNil(latest.priorYear(in: [differentPeriod]))
        let feb = ValleyFeverReport(.init(cutoff: SampleDay.parse("2025-02-28")!, cases: 35))
        let leap = ValleyFeverReport(.init(cutoff: SampleDay.parse("2024-02-29")!, cases: 0))
        XCTAssertEqual(feb.priorYear(in: [leap])?.cutoff, leap.cutoff)
        XCTAssertNil(feb.change(from: leap))
    }

    func testValleyFeverRefreshUpdatesCacheAndKeepsSuppressionDistinctFromZero() async throws {
        let container = try store()
        let context = container.mainContext
        try SurveillanceDataService.seedIfEmpty(context)
        let suite = "CaseTests-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "success"))
        try await service.refresh(into: context)
        try await service.refresh(into: context)
        let saved = try ModelContext(container).fetch(FetchDescriptor<ValleyFeverReport>(sortBy: [SortDescriptor(\.cutoff)]))
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.last?.cases, 17)
        XCTAssertNil(saved.first?.cases)
        XCTAssertNotNil(service.valleyFeverSyncedDate)
        XCTAssertEqual(SurveillanceDataService(defaults: prefs).valleyFeverSyncedDate, service.valleyFeverSyncedDate)
    }

    func testValleyFeverFailurePreservesPreviousCountsAndSyncTime() async throws {
        let container = try store()
        let context = container.mainContext
        try ValleyFeverClient.save([.init(cutoff: anchor, cases: 9)], into: context)
        let suite = "CaseTests-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set(anchor, forKey: "valleyFeverLastSyncedDate")
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "incompleteCasePage"))
        do { try await service.refresh(into: context); XCTFail("Expected an incomplete case response to fail") }
        catch { XCTAssertTrue(service.lastRefreshFailed) }
        let rows = try context.fetch(FetchDescriptor<ValleyFeverReport>())
        XCTAssertEqual(rows.map(\.cases), [9])
        XCTAssertEqual(service.valleyFeverSyncedDate, anchor)
        XCTAssertNotNil(service.measlesSyncedDate)
        XCTAssertNotNil(service.lastSyncedDate)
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
        XCTAssertEqual(rows.count, 3)
        let measles = PathogenSeries(.measles, records: rows)
        XCTAssertEqual(measles.points, [DailyPoint(date: anchor, value: 0.04)])
        XCTAssertFalse(measles.isExample)
        XCTAssertEqual(rows.first { $0.pathogen == .covid19 }?.normalizedConcentration, 0.2)
        XCTAssertEqual(rows.first { $0.pathogen == .influenzaB }?.normalizedConcentration, 0.02)
        XCTAssertEqual(rows.first { $0.pathogen == .influenzaB }?.isExample, false)
        XCTAssertNotNil(service.lastSyncedDate)
        XCTAssertNotNil(service.measlesSyncedDate)
        let days = try container.mainContext.fetch(FetchDescriptor<MeaslesDay>())
        XCTAssertEqual(days.first?.detected, false)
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
        XCTAssertNotNil(service.measlesSyncedDate)
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertFalse(service.isRefreshing)
    }
}

// The fixture checks the outgoing Kern filter, advances pages, and returns the real portal schema.
private final class PortalStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let url = request.url, url.host == CDCMeaslesClient.endpoint.host {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let filter = items?.first(where: { $0.name == "$where" })?.value ?? ""
            guard url.path == "/resource/akvg-8vrb.json", filter.contains("06029"),
                  filter.contains("mev_wt"), filter.contains("State_Territory") else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            if request.value(forHTTPHeaderField: "X-Response-Mode") == "cdcUnavailable" {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
            }
            respond([["sample_collect_date": "2024-03-01", "pcr_target_detect": "no"]], url: url)
            return
        }
        if let url = request.url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           items.contains(URLQueryItem(name: "resource_id", value: ValleyFeverClient.resourceID)) {
            guard items.contains(URLQueryItem(name: "filters", value: #"{"LOCATION":"KERN","METRIC_NAME":"N_CASES_PRELIMINARY"}"#)) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            func period(_ year: String, _ value: Any, annotation: Any = NSNull()) -> [String: Any] {
                ["DISEASE_NAME": "COCCIDIOIDOMYCOSIS", "LOCATION": "KERN", "LOCATION_LEVEL": "LHJ",
                 "METRIC_NAME": "N_CASES_PRELIMINARY", "DATE": "10/31/\(year)", "DATE_TYPE": "YTD",
                 "STRAT_ID": "YEAR", "STRAT_VALUE": year, "METRIC_VALUE": value, "DATA_ANNOTATION": annotation]
            }
            let total = request.value(forHTTPHeaderField: "X-Response-Mode") == "incompleteCasePage" ? 3 : 2
            respond(["success": true, "result": ["total": total,
                    "records": [period("2026", "17"), period("2025", NSNull(), annotation: "1")]]], url: url)
            return
        }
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
                      row(6,"fluav",503).merging(["quality_flag": "yes"]) { _, rhs in rhs },
                      row(7,"measles virus",40)]
        let page = Array(source.dropFirst(offset).prefix(2))
        let body: [String: Any] = ["success": true, "result": ["total": source.count, "records": page]]
        respond(body, url: url)
    }

    private func respond(_ body: Any, url: URL) {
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
