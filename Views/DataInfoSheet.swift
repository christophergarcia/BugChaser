import SwiftData
import SwiftUI

struct DataInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(SurveillanceDataService.self) private var service

    @Query(sort: \SurveillanceRecord.sampleDate, order: .reverse) private var samples: [SurveillanceRecord]
    @Query(sort: \MeaslesDay.date, order: .reverse) private var tests: [MeaslesDay]
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var cases: [ValleyFeverReport]
    @Query(sort: \RegionalWeek.date, order: .reverse) private var weeks: [RegionalWeek]
    @Environment(\.dynamicTypeSize) private var textSize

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
                            syncRow("CDPH wastewater", date: service.lastSyncedDate,
                                    latest: samples.first { !$0.isExample && $0.county == "Kern" }?.sampleDate)
                            syncRow("CDC measles", date: service.measlesSyncedDate,
                                    latest: tests.first?.date)
                            syncRow("Valley fever cases", date: service.valleyFeverSyncedDate,
                                    latest: cases.first?.cutoff, monthly: true)
                            ForEach(CDCRegionalFeed.allCases) { feed in
                                syncRow(feed.name, date: service.regionalSyncedDates[feed],
                                    latest: weeks.first { $0.dataset == feed.rawValue }?.date)
                            }
                        }
                        .reportCard()
                        Text("Clocks show the age of the latest report. Amber means over 14 days, or 45 days for monthly Valley fever counts. Saved reports are available offline.")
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
                        Text("CDC’s NREVSS network reports the share of positive lab tests. Western U.S. enteric results use a three-week average. HHS Region 9 respiratory results are weekly. HMPV means human metapneumovirus. Rhinovirus and enterovirus share one result. These figures are separate from Kern County wastewater levels.")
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

    private func syncRow(_ source: String, date: Date?, latest: Date?, monthly: Bool = false) -> some View {
        let timestamp = date?.formatted(date: .abbreviated, time: .shortened) ?? "Never"
        let age = ReportAge(latest, monthly: monthly)
        let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(source).font(.footnote.weight(.semibold))
                Text(timestamp).font(.footnote).foregroundStyle(BugChaserPalette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            AgeIndicator(age: age)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(source), \(timestamp), latest report, \(age.label)")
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
