import Foundation
import Observation
import SwiftData

enum FeedError: LocalizedError {
    case missingSeed, invalidData, unavailable, noSamples, changedDuringRefresh

    var errorDescription: String? {
        switch self {
        case .missingSeed: "The bundled sample history could not be found."
        case .invalidData: "The data source returned an unreadable sample."
        case .unavailable: "The California data portal is unavailable."
        case .noSamples: "The portal returned no usable Kern County measurements."
        case .changedDuringRefresh: "The portal updated during this refresh. Please try again."
        }
    }
}

struct CDPHClient {
    static let resourceID = "2742b824-3736-4292-90a9-7fad98e94c06"
    static let endpoint = URL(string: "https://data.chhs.ca.gov/api/3/action/datastore_search")!
    static let source = URL(string: "https://data.ca.gov/%40california-department-of-public-health/cdph-wastewater-surveillance-data-california")!

    let resourceID: String
    let session: URLSession
    let pageSize: Int

    init(resourceID: String = Self.resourceID, session: URLSession = URLSession(configuration: .ephemeral),
         pageSize: Int = 1_000) {
        self.resourceID = resourceID
        self.session = session
        self.pageSize = pageSize
    }

    private struct Envelope: Decodable {
        let success: Bool
        let result: Page?
    }

    private struct Page: Decodable {
        let records: [PortalRow]
        let total: Int
    }

    func fetch() async throws -> [Sample] {
        var offset = 0
        var expectedTotal: Int?
        var lastID = -1
        var groups: [String: [Sample]] = [:]
        repeat {
            try Task.checkCancellation()
            var url = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
            url.queryItems = [
                URLQueryItem(name: "resource_id", value: resourceID),
                URLQueryItem(name: "filters", value: #"{"county_treatmentplant":"Kern"}"#),
                URLQueryItem(name: "fields", value: PortalRow.fields),
                URLQueryItem(name: "sort", value: "_id asc"),
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            guard let requestURL = url.url else { throw FeedError.invalidData }
            var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw FeedError.unavailable
            }
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            guard envelope.success, let page = envelope.result else { throw FeedError.unavailable }
            if let expectedTotal, expectedTotal != page.total { throw FeedError.changedDuringRefresh }
            expectedTotal = page.total
            if page.records.isEmpty && offset < page.total { throw FeedError.changedDuringRefresh }
            for row in page.records {
                guard row._id > lastID else { throw FeedError.changedDuringRefresh }
                lastID = row._id
                if let sample = try row.sample() { groups[sample.id, default: []].append(sample) }
            }
            offset += page.records.count
        } while offset < (expectedTotal ?? 0)

        guard !groups.isEmpty else { throw FeedError.noSamples }
        return groups.values.map { samples in
            let first = samples[0]
            return Sample(pathogen: first.pathogen, sampleDate: first.sampleDate,
                          normalizedConcentration: samples.reduce(0) { $0 + $1.normalizedConcentration } / Double(samples.count),
                          sewershed: first.sewershed)
        }
    }
}

// CKAN's published field names are part of the wire format.
private struct PortalRow: Decodable {
    static let fields = [
        "_id", "county_treatmentplant", "pcr_target", "sample_collect_date", "site_id", "label_name",
        "pcr_target_avg_conc", "pcr_target_units", "hum_frac_target_mic", "hum_frac_mic_conc",
        "hum_frac_mic_unit", "qc_ignore", "dashboard_ignore", "analysis_ignore", "quality_flag"
    ].joined(separator: ",")

    let _id: Int
    let county_treatmentplant: String
    let pcr_target: String?
    let sample_collect_date: String?
    let site_id: String?
    let label_name: String?
    let pcr_target_avg_conc: PortalNumber?
    let pcr_target_units: String?
    let hum_frac_target_mic: String?
    let hum_frac_mic_conc: PortalNumber?
    let hum_frac_mic_unit: String?
    let qc_ignore: String?
    let dashboard_ignore: String?
    let analysis_ignore: String?
    let quality_flag: String?

    func sample() throws -> Sample? {
        func clean(_ value: String?) -> String {
            (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        guard clean(county_treatmentplant) == "kern",
              [qc_ignore, dashboard_ignore, analysis_ignore, quality_flag].allSatisfy({ ["", "no", "false", "0"].contains(clean($0)) }),
              ["pepper mild mottle virus", "pmmov"].contains(clean(hum_frac_target_mic)) else { return nil }
        let pathogen: Pathogen
        switch clean(pcr_target) {
        case "measles", "measles virus", "mev": pathogen = .measles
        case "sars-cov-2": pathogen = .covid19
        case "fluav", "influenza a": pathogen = .influenzaA
        case "flubv", "influenza b": pathogen = .influenzaB
        case "rsv": pathogen = .rsv
        case "nov gii", "norovirus gii": pathogen = .norovirus
        case "rhinovirus", "human rhinovirus", "hrv": pathogen = .rhinovirus
        default: return nil
        }

        // Compare like units only. Older portal batches can contain logarithmic measurements.
        let units = clean(pcr_target_units)
        guard units == clean(hum_frac_mic_unit),
              let target = pcr_target_avg_conc?.value, let marker = hum_frac_mic_conc?.value else { return nil }
        let ratio: Double
        switch units {
        case "copies/l wastewater", "copies/ml wastewater", "copies/g dry sludge":
            guard target >= 0, marker > 0 else { return nil }
            ratio = target / marker
        case "log10 copies/l wastewater":
            ratio = pow(10, target - marker)
        default: return nil
        }
        guard ratio.isFinite else { return nil }
        guard let rawDate = sample_collect_date, let date = SampleDay.parse(String(rawDate.prefix(10))) else {
            throw FeedError.invalidData
        }
        let site = [label_name, site_id].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let site else { throw FeedError.invalidData }
        return Sample(pathogen: pathogen, sampleDate: date, normalizedConcentration: ratio, sewershed: site)
    }
}

private struct PortalNumber: Decodable {
    let value: Double?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) { value = number }
        else { value = Double(try container.decode(String.self)) }
    }
}

@MainActor @Observable
final class SurveillanceDataService {
    private(set) var lastSyncedDate: Date?
    private(set) var measlesSyncedDate: Date?
    private(set) var valleyFeverSyncedDate: Date?
    private(set) var regionalSyncedDates: [CDCRegionalFeed: Date] = [:]
    private(set) var isRefreshing = false
    private(set) var message: String?
    private(set) var lastRefreshFailed = false
    @ObservationIgnored private var attemptedLaunchSync = false
    let dashboard: DashboardSettings
    let watchlist: Watchlist
    private let defaults: UserDefaults
    private let client: CDPHClient
    static let syncKey = "lastSyncedDate"
    static let valleyFeverSyncKey = "valleyFeverLastSyncedDate"
    static let measlesSyncKey = "cdcMeaslesLastSyncedDate"

    init(defaults: UserDefaults = .standard, client: CDPHClient = CDPHClient()) {
        dashboard = DashboardSettings(defaults: defaults)
        watchlist = Watchlist(defaults: defaults)
        self.defaults = defaults
        self.client = client
        lastSyncedDate = defaults.object(forKey: Self.syncKey) as? Date
        measlesSyncedDate = defaults.object(forKey: Self.measlesSyncKey) as? Date
        valleyFeverSyncedDate = defaults.object(forKey: Self.valleyFeverSyncKey) as? Date
        for feed in CDCRegionalFeed.allCases {
            regionalSyncedDates[feed] = defaults.object(forKey: feed.syncKey) as? Date
        }
    }

    private(set) var activity: WastewaterActivity?
    private static let activityKey = "cdcSiteMedians"

    func loadActivity() async {
        if activity == nil {
            activity = defaults.data(forKey: Self.activityKey).flatMap { try? WastewaterActivity(data: $0) }
                ?? WastewaterActivity.bundled
        }
        let syncKey = "cdcActivitySync"
        if let last = defaults.object(forKey: syncKey) as? Date, last >= (lastSyncedDate ?? .distantPast),
           SampleDay.calendar.isDate(last, inSameDayAs: .now), activity != nil { return }
        guard let data = try? await WastewaterActivity.fetch(session: client.session),
              let updated = try? WastewaterActivity(data: data),
              activity.map({ updated.canReplace($0) }) ?? true, !Task.isCancelled else { return }
        defaults.set(data, forKey: Self.activityKey)
        defaults.set(Date.now, forKey: syncKey)
        activity = updated
    }

    static func decodeSeed(bundle: Bundle = .main) throws -> [Sample] {
        struct Seed: Decodable { let records: [Sample] }
        guard let url = bundle.url(forResource: "kern_wastewater_seed", withExtension: "json") else {
            throw FeedError.missingSeed
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            guard let date = SampleDay.parse(try container.decode(String.self)) else { throw FeedError.invalidData }
            return date
        }
        let records = try decoder.decode(Seed.self, from: Data(contentsOf: url)).records
        let requiredSeedPathogens: Set<Pathogen> = [.covid19, .influenzaA, .rsv]
        guard requiredSeedPathogens.isSubset(of: Set(records.map(\.pathogen))),
              records.allSatisfy({ !$0.isExample && $0.county == "Kern" && !$0.sewershed.isEmpty &&
                  $0.normalizedConcentration.isFinite && $0.normalizedConcentration >= 0 }) else {
            throw FeedError.invalidData
        }
        return records
    }

    static func seedIfEmpty(_ context: ModelContext) throws {
        // Earlier bundles included illustrative flu B. Keep every measured row, including revisions.
        let examples = try context.fetch(FetchDescriptor<SurveillanceRecord>(
            predicate: #Predicate { $0.isExample == true }
        ))
        if !examples.isEmpty {
            for record in examples { context.delete(record) }
            try context.save()
        }
        if try context.fetchCount(FetchDescriptor<SurveillanceRecord>()) == 0 {
            try upsert(decodeSeed(), into: context)
        }
        if try context.fetchCount(FetchDescriptor<MeaslesDay>()) == 0 {
            try CDCMeaslesClient.save(CDCMeaslesClient.bundledDays(), into: context)
        }
        if try context.fetchCount(FetchDescriptor<ValleyFeverReport>()) == 0 {
            try ValleyFeverClient.save(ValleyFeverClient.bundledReports(), into: context)
        }
        for feed in CDCRegionalFeed.allCases where try context.fetchCount(feed.descriptor()) == 0 {
            try feed.save(feed.bundledWeeks(), into: context)
        }
    }

    static func upsert(_ samples: [Sample], into context: ModelContext) throws {
        // A synchronous transaction serializes both duplicates in a page and later revisions.
        try context.transaction {
            var existing = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<SurveillanceRecord>()).map { ($0.id, $0) })
            for sample in samples {
                if let record = existing[sample.id] {
                    if !record.isExample && sample.isExample { continue }
                    record.normalizedConcentration = sample.normalizedConcentration
                    record.isExample = sample.isExample
                } else {
                    let record = SurveillanceRecord(sample)
                    context.insert(record)
                    existing[record.id] = record
                }
            }
            try context.save()
        }
    }

    struct RefreshPlan: Sendable {
        let wastewater: Bool
        let measles: Bool
        let valleyFever: Bool
        let regional: Set<CDCRegionalFeed>

        init(wastewater: Date? = nil, measles: Date? = nil, valleyFever: Date? = nil,
             regional: [CDCRegionalFeed: Date] = [:]) {
            self.wastewater = wastewater == nil
            self.measles = measles == nil
            self.valleyFever = valleyFever == nil
            self.regional = Set(CDCRegionalFeed.allCases.filter { regional[$0] == nil })
        }

        var isEmpty: Bool { !wastewater && !measles && !valleyFever && regional.isEmpty }
    }

    func syncOnFirstLaunch(into context: ModelContext) async {
        // One attempt across windows. Only successful saves have a date, so a
        // later launch can retry missing feeds without downloading the others.
        guard !attemptedLaunchSync, !Task.isCancelled else { return }
        attemptedLaunchSync = true
        let pending = RefreshPlan(wastewater: lastSyncedDate, measles: measlesSyncedDate,
                                  valleyFever: valleyFeverSyncedDate, regional: regionalSyncedDates)
        try? await refresh(into: context, plan: pending)
    }

    #if os(iOS)
    func updateWidgets(from context: ModelContext) {
        // Isolated preview and test stores must never replace a user's live widget.
        guard defaults === UserDefaults.standard else { return }
        WidgetSnapshot.publish(from: context, watched: watchlist.watched)
    }
    #endif

    func refresh(into context: ModelContext, plan: RefreshPlan = RefreshPlan()) async throws {
        guard !plan.isEmpty, !isRefreshing else { return }
        isRefreshing = true
        message = nil
        defer { isRefreshing = false }
        #if os(iOS)
        // Include successful feeds even if another feed failed or was cancelled.
        defer { updateWidgets(from: context) }
        let baseline = watchlist.baseline(in: context)
        #endif
        async let cdphSamples = plan.wastewater ? client.fetch() : nil
        async let cdcDays = plan.measles ? CDCMeaslesClient.fetch(session: client.session) : nil
        async let valleyFever = plan.valleyFever ? ValleyFeverClient.fetch(session: client.session) : nil
        async let regional = refreshRegional(plan.regional, into: context)
        var failures: [(source: String, error: Error)] = []
        do {
            if let samples = try await cdphSamples {
                try Task.checkCancellation()
                try Self.upsert(samples, into: context)
                let now = Date()
                defaults.set(now, forKey: Self.syncKey)
                lastSyncedDate = now
            }
        } catch { failures.append(("CDPH wastewater", error)) }

        do {
            if let days = try await cdcDays {
                try Task.checkCancellation()
                try CDCMeaslesClient.save(days, into: context)
                let now = Date()
                defaults.set(now, forKey: Self.measlesSyncKey)
                measlesSyncedDate = now
            }
        } catch { failures.append(("CDC measles", error)) }

        do {
            if let reports = try await valleyFever {
                try Task.checkCancellation()
                try ValleyFeverClient.save(reports, into: context)
                let now = Date()
                defaults.set(now, forKey: Self.valleyFeverSyncKey)
                valleyFeverSyncedDate = now
            }
        } catch { failures.append(("CDPH Valley fever", error)) }

        failures += await regional

        try Task.checkCancellation()
        #if os(iOS)
        if let baseline { await watchlist.notify(since: baseline, in: context) }
        #endif
        lastRefreshFailed = !failures.isEmpty
        if let first = failures.first {
            let sources = failures.map(\.source).joined(separator: ", ")
            message = "Couldn’t refresh \(sources). Saved data for those sources is available."
            throw first.error
        }
        message = "Refresh complete. The latest available reports are saved."
    }

    private func refreshRegional(_ feeds: Set<CDCRegionalFeed>, into context: ModelContext) async
        -> [(source: String, error: Error)] {
        let session = client.session
        // Fetch independently, but save on the owning actor as each response arrives.
        return await withTaskGroup(of: (CDCRegionalFeed, Result<[Date: Double], Error>).self) { group in
            for feed in feeds {
                group.addTask {
                    do { return (feed, .success(try await feed.fetch(session: session))) }
                    catch { return (feed, .failure(error)) }
                }
            }
            var errors = [CDCRegionalFeed: Error]()
            for await (feed, result) in group {
                do {
                    try Task.checkCancellation()
                    try feed.save(result.get(), into: context)
                    let now = Date()
                    defaults.set(now, forKey: feed.syncKey)
                    regionalSyncedDates[feed] = now
                } catch { errors[feed] = error }
            }
            return CDCRegionalFeed.allCases.compactMap { feed in
                errors[feed].map { ("CDC \(feed.name)", $0) }
            }
        }
    }
}
