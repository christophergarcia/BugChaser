import Charts
import MapKit
import SwiftData
import SwiftUI

struct SamplingMap: View {
    @Binding var scope: ReportMix.Scope
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var area = SamplingArea.east
    @State private var camera: MapCameraPosition = .region(overview)

    private static let overview = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.349, longitude: -119.028),
        span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.32))

    var body: some View {
        let observations = area.observations(in: records)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                map
                Text("Pins mark approximate centers of wastewater service areas. They don’t show collection points or neighborhood boundaries.")
                    .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    ForEach(SamplingArea.allCases) { site in
                        Button {
                            area = site
                            camera = .region(Self.overview)
                        } label: {
                            Text(site.name).frame(maxWidth: .infinity, minHeight: 44)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(area == site ? BugChaserPalette.canvas : BugChaserPalette.greenAccent)
                                .background(area == site ? BugChaserPalette.greenAccent : BugChaserPalette.greenAccent.opacity(0.1),
                                            in: RoundedRectangle(cornerRadius: 12))
                        }
                        .accessibilityAddTraits(area == site ? .isSelected : [])
                        .accessibilityIdentifier("area.\(site.id == .east ? "east" : "west")")
                    }
                }
                SectionHeading(area.name)
                if observations.isEmpty {
                    Text("No observed samples saved for this area. Pull down on the dashboard to check for updates.")
                        .foregroundStyle(BugChaserPalette.muted)
                        .accessibilityIdentifier("area.empty")
                } else {
                    Text("Latest readings in copies per million PMMoV. Each trend compares two 14-day periods at this site.")
                        .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                    ForEach(observations, id: \.pathogen) { series in
                        if let latest = series.points.last { reading(series, latest: latest) }
                    }
                    if observations.contains(where: { service.dashboard.shows($0.pathogen.reportSeries) }) {
                        Button {
                            scope = .site(area.rawValue)
                            dismiss()
                        } label: {
                            Label("Filter dashboard chart to this site", systemImage: "chart.pie")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("area.filter")
                    } else {
                        Text("These reports are hidden on your dashboard. Choose Customize to show them.")
                            .font(.footnote)
                    }
                }
                Link("California wastewater surveillance data", destination: CDPHClient.source)
                    .font(.footnote.bold()).frame(minHeight: 44)
            }
            .padding(18).frame(maxWidth: 800).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas)
        .foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Sampling areas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Reset map") {
                camera = .region(Self.overview)
            }
            .disabled(!camera.positionedByUser)
            .accessibilityHint("Restores the view of both sampling areas.")
        }
        .onAppear {
            if case .site(let name) = scope, let site = SamplingArea(label: name) { area = site }
        }
    }

    private var map: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            ForEach(SamplingArea.allCases) { site in
                Annotation(site.name, coordinate: .init(latitude: site.latitude, longitude: site.longitude)) {
                    Button { area = site } label: {
                        Image(systemName: area == site ? "drop.fill" : "drop")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(area == site ? Color(red: 0, green: 0.42, blue: 0.34) : Color(red: 0.14, green: 0.32, blue: 0.51), in: Circle())
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            .shadow(radius: 3, y: 2)
                    }
                    .accessibilityLabel(site.name)
                    .accessibilityAddTraits(area == site ? .isSelected : [])
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 275)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private func reading(_ series: PathogenSeries, latest: DailyPoint) -> some View {
        let older = ReportAge(latest.date).isOlder
        let start = SampleDay.offset(-89, from: latest.date)
        let points = series.points.filter { $0.date >= start }
        return VStack(alignment: .leading, spacing: 6) {
            Label(series.pathogen.name, systemImage: series.pathogen.symbol)
                .font(.headline).foregroundStyle(series.pathogen.accent)
            if older {
                Label("Older sample · \(SampleDay.label(latest.date))", systemImage: "clock")
                    .font(.subheadline.bold()).foregroundStyle(BugChaserPalette.forecast)
            } else {
                Text(SampleDay.label(latest.date)).font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            }
            Text(latest.perMillion.formatted(.number.precision(.significantDigits(1...4))))
                .font(.title2.bold().monospacedDigit())
            if series.summary.direction != nil {
                Text(older ? "At that time · \(series.summary.trendLabel)" : series.summary.trendLabel)
                    .font(.subheadline)
            }
            Chart(points) { point in
                PointMark(x: .value("Date", point.date), y: .value("Copies per million PMMoV", point.perMillion))
                    .foregroundStyle(series.pathogen.accent)
                    .accessibilityLabel(SampleDay.label(point.date))
            }
            .chartXScale(domain: start...latest.date)
            .chartXAxis {
                AxisMarks(values: [start, latest.date]) { tick in
                    if let date = tick.as(Date.self) {
                        AxisValueLabel(anchor: date == start ? .topLeading : .topTrailing) {
                            Text(SampleDay.label(date, year: false))
                        }
                    }
                }
            }
            .frame(height: 110)
            .accessibilityLabel("\(series.pathogen.name) · 90 days at \(area.name)")
        }
        .reportCard()
        .accessibilityIdentifier("area.reading.\(series.pathogen.rawValue)")
    }
}
