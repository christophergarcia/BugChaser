import SwiftData
import SwiftUI

@main
struct BugChaserApp: App {
    @State private var store = LocalStore.open()
    @State private var service = SurveillanceDataService()

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                DashboardView()
                    .modelContainer(container)
                    .environment(service)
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
    static func open(inMemory: Bool = false) -> Result<ModelContainer, Error> {
        Result {
            let config = ModelConfiguration(isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
            let container = try ModelContainer(for: SurveillanceRecord.self, MeaslesDay.self, ValleyFeverReport.self, RegionalWeek.self, configurations: config)
            try SurveillanceDataService.seedIfEmpty(container.mainContext)
            return container
        }
    }
}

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
