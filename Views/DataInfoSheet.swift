import SwiftData
import SwiftUI

struct DataInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(SurveillanceDataService.self) private var service

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Eyebrow(text: "On this device").foregroundStyle(WatchPalette.muted)
                        Text("Sync status").font(.title2.bold())
                        LabeledContent("Last successful sync") {
                            Text(service.lastSyncedDate?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                        }
                        .font(.subheadline)
                        Text(service.lastSyncedDate == nil ? "Your bundled history is available offline." :
                                "Your saved measurements are available offline.")
                            .font(.subheadline).foregroundStyle(WatchPalette.muted)
                        Button {
                            Task { try? await service.refresh(into: context) }
                        } label: {
                            HStack(spacing: 8) {
                                if service.isRefreshing { ProgressView().tint(.white) }
                                else { Image(systemName: "arrow.clockwise") }
                                Text(service.isRefreshing ? "Refreshing…" : "Refresh Data").bold()
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.12, green: 0.36, blue: 0.29))
                        .disabled(service.isRefreshing)
                        if let message = service.message {
                            Label(message, systemImage: service.lastRefreshFailed ? "exclamationmark.circle" : "checkmark.circle")
                                .font(.footnote).foregroundStyle(WatchPalette.muted)
                        }
                    }
                    .padding(18).modifier(WatchPanel())

                    infoSection("About wastewater surveillance", symbol: "water.waves") {
                        Text("People can shed traces of viruses into wastewater. Testing shared community samples helps track changes in circulation, including among people who never seek a test.")
                        Text("Sampling covers participating sewersheds. Local trends can differ across Kern County.")
                    }
                    infoSection("How to read activity", symbol: "chart.xyaxis.line") {
                        Text("We divide viral concentrations by a wastewater marker called PMMoV. The chart shows the daily mean across reporting sites, in viral copies per million marker copies.")
                        Text("Each trend compares two 14-day sample averages. A change above +15% is rising and below −15% is falling. Unsampled days contribute no value.")
                        Text("Activity compares the latest 7-day average with earlier 7-day averages for that virus. The 40th, 75th and 90th percentiles mark moderate, high and very high activity. These local bands can change as history grows.")
                    }
                    infoSection("Data source", symbol: "building.columns") {
                        Text("California Department of Public Health, Cal-SuWers network. Public CHHS records are filtered to Kern, normalized and averaged by site and sample day. The source is licensed under CC BY.")
                        Link(destination: CDPHClient.source) {
                            Label("CDPH Wastewater Surveillance", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    Text("For informational awareness only. This app does not provide medical advice or estimate your individual risk.")
                        .font(.footnote).foregroundStyle(WatchPalette.muted)
                }
                .padding(18).frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            .background(WatchPalette.canvas).foregroundStyle(WatchPalette.ink)
            .navigationTitle("Data & sync").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(WatchPalette.pine)
        .presentationDragIndicator(.visible)
    }

    private func infoSection<Content: View>(_ title: String, symbol: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(WatchPalette.ink)
            content()
        }
        .font(.subheadline).foregroundStyle(WatchPalette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).modifier(WatchPanel())
    }
}
