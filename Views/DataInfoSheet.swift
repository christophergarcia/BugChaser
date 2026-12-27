import SwiftData
import SwiftUI

struct DataInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(SurveillanceDataService.self) private var service

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            ReportTitle("Last synced")
                            Spacer()
                            RadarArtwork(refreshing: service.isRefreshing)
                                .frame(width: 78, height: 52)
                        }
                        VStack(alignment: .leading, spacing: 18) {
                            syncRow("CDPH wastewater", date: service.lastSyncedDate)
                            syncRow("CDC measles", date: service.measlesSyncedDate)
                            syncRow("Valley fever cases", date: service.valleyFeverSyncedDate)
                            ForEach(CDCRegionalFeed.allCases) { feed in
                                syncRow(feed.name, date: service.regionalSyncedDates[feed])
                            }
                        }
                        .reportCard()
                        Text("Bundled history and saved reports are available offline.")
                            .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                        Button {
                            Task { try? await service.refresh(into: context) }
                        } label: {
                            HStack(spacing: 8) {
                                if service.isRefreshing { ProgressView() }
                                else { Image(systemName: "arrow.clockwise") }
                                Text(service.isRefreshing ? "Refreshing…" : "Refresh Data").bold()
                            }
                            .foregroundStyle(BugChaserPalette.canvas)
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent).tint(BugChaserPalette.greenAccent)
                        .disabled(service.isRefreshing)
                        if let message = service.message {
                            Label(message, systemImage: service.lastRefreshFailed ? "exclamationmark.circle" : "checkmark.circle")
                                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                        }
                    }

                    infoSection("About wastewater surveillance") {
                        Text("People can shed traces of viruses into wastewater. Testing shared community samples helps track changes in circulation, including among people who never seek a test.")
                        Text("Sampling covers participating sewersheds. Local trends can differ across Kern County.")
                    }
                    infoSection("How to read concentration trends") {
                        Text("We divide viral concentrations by a wastewater marker called PMMoV. The chart shows the daily mean across reporting sites, in viral copies per million marker copies.")
                        Text("Each trend compares two 14-day sample averages. A change above +15% is rising and below −15% is falling. Unsampled days contribute no value.")
                        Text("Activity compares the latest 7-day average with earlier 7-day averages for that virus. The 40th, 75th and 90th percentiles mark moderate, high and very high activity. These local bands can change as history grows.")
                    }
                    infoSection("Regional lab trends") {
                        Text("CDC’s NREVSS network reports the share of positive lab tests. The norovirus chart shows a three-week average for the Western U.S. The weekly HHS Region 9 chart combines rhinovirus and enterovirus. These figures are separate from Kern County wastewater levels.")
                        ForEach(CDCRegionalFeed.allCases) { feed in
                            Link(destination: feed.source) {
                                Label("CDC · \(feed.name)", systemImage: "arrow.up.right.square")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(BugChaserPalette.greenAccent)
                            }
                        }
                    }
                    infoSection("Local data sources") {
                        Text("California Department of Public Health, Cal-SuWers network. Public CHHS records are filtered to Kern, normalized and averaged by site and sample day. The source is licensed under CC BY.")
                        Link(destination: CDPHClient.source) {
                            Label("CDPH Wastewater Surveillance", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(BugChaserPalette.greenAccent)
                        }
                        Text("Measles detection results come from state and local public health submissions to CDC’s National Wastewater Surveillance System. The app shows tested days for sites serving Kern County.")
                        Link(destination: CDCMeaslesClient.source) {
                            Label("CDC wastewater data for measles", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(BugChaserPalette.greenAccent)
                        }
                        Text("Valley fever counts come from CDPH’s monthly preliminary year-to-date reports by local health jurisdiction.")
                        Link(destination: ValleyFeverClient.source) {
                            Label("CDPH Valley fever case reports", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(BugChaserPalette.greenAccent)
                        }
                    }
                    Text("For informational awareness only. This app does not provide medical advice or estimate your individual risk.")
                        .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                }
                .padding(.horizontal, 21).padding(.top, 8).padding(.bottom, 30).frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
            .navigationTitle("Data & sync").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(BugChaserPalette.greenAccent)
        .presentationDragIndicator(.visible)
    }

    private func syncRow(_ source: String, date: Date?) -> some View {
        let timestamp = date?.formatted(date: .abbreviated, time: .shortened) ?? "Never"
        return VStack(alignment: .leading, spacing: 3) {
            Text(source).font(.footnote.weight(.semibold))
            Text(timestamp).font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(source), \(timestamp)")
        .accessibilityIdentifier("sync.\(source)")
    }

    private func infoSection<Content: View>(_ title: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider().padding(.bottom, 8)
            Text(title).font(.headline).foregroundStyle(BugChaserPalette.ink).accessibilityAddTraits(.isHeader)
            content()
        }
        .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
