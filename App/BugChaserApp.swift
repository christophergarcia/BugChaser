import SwiftData
import SwiftUI

@main
struct BugChaserApp: App {
    @State private var store = LocalStore.open()
    @State private var service = LocalStore.service()

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                DashboardView()
                    .modelContainer(container)
                    .environment(service)
                    .task { await service.syncOnFirstLaunch(into: container.mainContext) }
            case .failure(let error):
                ContentUnavailableView {
                    Label("Saved history unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    Button("Try again") { store = LocalStore.open() }.buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

@MainActor
enum LocalStore {
    private static var testing: Bool {
        #if DEBUG || targetEnvironment(simulator)
        let process = ProcessInfo.processInfo
        return process.arguments.contains("-BugChaserUITests") || process.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }

    static func service() -> SurveillanceDataService {
        #if DEBUG || targetEnvironment(simulator)
        if testing {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [OfflineProtocol.self]
            let defaults = UserDefaults(suiteName: "BugChaserTests-\(UUID())")!
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-BugChaserUITests") && !args.contains("-BugChaserFirstLaunch") {
                // The regular dashboard fixture represents a previously synced installation.
                let keys = [SurveillanceDataService.syncKey, SurveillanceDataService.measlesSyncKey,
                            SurveillanceDataService.valleyFeverSyncKey] + CDCRegionalFeed.allCases.map(\.syncKey)
                let saved = SampleDay.parse("2024-03-01")!
                defaults.register(defaults: Dictionary(uniqueKeysWithValues: keys.map { ($0, saved) }))
            }
            return SurveillanceDataService(defaults: defaults,
                                           client: CDPHClient(session: URLSession(configuration: config)))
        }
        #endif
        return SurveillanceDataService()
    }

    static func open(inMemory: Bool = false) -> Result<ModelContainer, Error> {
        Result {
            let config = ModelConfiguration(isStoredInMemoryOnly: inMemory || testing, cloudKitDatabase: .none)
            let container = try ModelContainer(for: SurveillanceRecord.self, MeaslesDay.self, ValleyFeverReport.self, RegionalWeek.self, configurations: config)
            #if DEBUG || targetEnvironment(simulator)
            if testing {
                if ProcessInfo.processInfo.arguments.contains("-BugChaserUITests") {
                    try populateCharts(container.mainContext)
                }
                return container
            }
            #endif
            try SurveillanceDataService.seedIfEmpty(container.mainContext)
            return container
        }
    }
}

#if DEBUG || targetEnvironment(simulator)
private final class OfflineProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

private extension LocalStore {
    static func populateCharts(_ context: ModelContext) throws {
        let end = SampleDay.parse("2024-03-01")!
        for day in stride(from: 0, through: 360, by: 7) {
            context.insert(MeaslesDay(date: SampleDay.offset(-day, from: end), detected: day % 91 == 7))
        }
        for year in 2021...2023 {
            let cutoff = SampleDay.parse("\(year)-12-31")!
            context.insert(ValleyFeverReport(.init(cutoff: cutoff, cases: 300 + 30 * (year - 2021))))
        }
        for (index, series) in [Pathogen.covid19, .influenzaA, .influenzaB, .rsv].enumerated() {
            for day in 0..<120 {
                let value = Double(20 + 3 * index + day % 7) + 12 * sin(Double(day) / 13 + Double(index * 2))
                let row = Sample(pathogen: series, sampleDate: SampleDay.offset(-day, from: end),
                                 normalizedConcentration: value / 100_000, sewershed: "Test site",
                                 isExample: series == .influenzaB)
                context.insert(SurveillanceRecord(row))
            }
        }
        for feed in CDCRegionalFeed.allCases {
            for week in 0..<53 {
                context.insert(RegionalWeek(feed: feed, date: SampleDay.offset(-7 * week, from: end),
                                            percent: Double(1 + (week + (feed == .norovirus ? 4 : 11)) % 20)))
            }
        }
        try context.save()
    }
}

#endif

#if DEBUG
@MainActor
private struct BugChaserPreview<Content: View>: View {
    let content: Content
    @State private var store = LocalStore.open(inMemory: true)
    @State private var service = SurveillanceDataService(defaults: UserDefaults(suiteName: "BugChaserPreviews")!)

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        switch store {
        case .success(let container): content.modelContainer(container).environment(service)
        case .failure(let error): Text(error.localizedDescription)
        }
    }
}

#Preview("Dashboard · Light") { BugChaserPreview { DashboardView() }.preferredColorScheme(.light) }
#Preview("Dashboard · Dark") { BugChaserPreview { DashboardView() }.preferredColorScheme(.dark) }
#Preview("Detail · Light") { BugChaserPreview { NavigationStack { PathogenDetailView(pathogen: .covid19) } }.preferredColorScheme(.light) }
#Preview("Detail · Dark") { BugChaserPreview { NavigationStack { PathogenDetailView(pathogen: .covid19) } }.preferredColorScheme(.dark) }
#Preview("Data & sync · Light") { BugChaserPreview { DataInfoSheet() }.preferredColorScheme(.light) }
#Preview("Data & sync · Dark") { BugChaserPreview { DataInfoSheet() }.preferredColorScheme(.dark) }
#endif
