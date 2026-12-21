import Charts
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @Query(sort: \MeaslesDay.date) private var measlesDays: [MeaslesDay]
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingInfo = false

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if widthClass == .regular && !typeSize.isAccessibilitySize {
                    let overview = ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            countyHeader
                            sectionTitle("Local surveillance")
                            localReports
                            regionalReports
                            syncFooter
                        }
                        .padding(16)
                    }
                    let trends = ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            sectionTitle("Respiratory trends")
                            respiratoryReports
                        }
                        .padding(16)
                    }
                    if #available(iOS 27.1, *), !geometry.reservedRegions(kind: .division).isEmpty {
                        ArrangementView { overview } secondary: { trends }
                            .arrangementViewStyle(.split)
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            overview.frame(width: min(460, geometry.size.width * 0.48))
                            Divider()
                            trends
                        }
                        .frame(maxWidth: 1100).frame(maxWidth: .infinity)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            countyHeader
                            sectionTitle("Local surveillance").padding(.top, 10)
                            let columns = typeSize.isAccessibilitySize
                                ? [GridItem(.flexible())]
                                : [GridItem(.adaptive(minimum: 262), spacing: 12, alignment: .top)]
                            LazyVGrid(columns: columns, spacing: 12) {
                                localReports
                                respiratoryReports
                            }
                            regionalReports
                            syncFooter
                        }
                        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 24)
                    }
                }
            }
            .background(BugChaserPalette.canvas)
            .foregroundStyle(BugChaserPalette.ink)
            .navigationTitle("Bug Chaser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 7) {
                        Image(systemName: "scope")
                            .font(.body.bold()).foregroundStyle(BugChaserPalette.countyGreen)
                        Text("Bug Chaser").font(.headline.weight(.bold))
                    }
                    .foregroundStyle(BugChaserPalette.ink)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingInfo = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("Data and sync information")
                }
            }
            .toolbarBackground(BugChaserPalette.canvas, for: .navigationBar)
            .navigationDestination(for: Pathogen.self) { PathogenDetailView(pathogen: $0) }
            .navigationDestination(for: CDCRegionalFeed.self) { RegionalTrendDetail(feed: $0) }
            .refreshable { try? await service.refresh(into: context) }
            .sheet(isPresented: $showingInfo) { DataInfoSheet() }
        }
        .tint(BugChaserPalette.greenAccent)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var localReports: some View {
        pathogenLink(.measles)
        NavigationLink { ValleyFeverDetailView() } label: { ValleyFeverCard() }
            .buttonStyle(.plain)
        if records.contains(where: { $0.pathogen == .norovirus && !$0.isExample }) {
            pathogenLink(.norovirus)
        }
    }

    @ViewBuilder private var respiratoryReports: some View {
        ForEach([Pathogen.covid19, .influenzaA, .influenzaB, .rsv]) { pathogen in pathogenLink(pathogen) }
        if records.contains(where: { $0.pathogen == .rhinovirus && !$0.isExample }) {
            pathogenLink(.rhinovirus)
        }
    }

    @ViewBuilder private var regionalReports: some View {
        sectionTitle("Regional lab trends").padding(.top, 10)
        ForEach(CDCRegionalFeed.allCases) { feed in
            NavigationLink(value: feed) { RegionalTrendCard(feed: feed) }
                .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var syncFooter: some View {
        if let message = service.message {
            Text(message).font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
        Button { showingInfo = true } label: {
            Label("CDPH & CDC surveillance data", systemImage: "chart.bar.doc.horizontal")
                .font(.footnote.weight(.medium)).foregroundStyle(BugChaserPalette.muted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
    }

    private func pathogenLink(_ pathogen: Pathogen) -> some View {
        NavigationLink(value: pathogen) {
            PathogenCard(series: PathogenSeries(pathogen, records: records),
                         measlesDay: pathogen == .measles ? measlesDays.last : nil)
        }
        .buttonStyle(.plain)
    }

    private var countyHeader: some View {
        let latest = [records.last(where: { !$0.isExample })?.sampleDate, measlesDays.last?.date].compactMap { $0 }.max()
        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    countyTitle.fixedSize(horizontal: true, vertical: false)
                    RadarArtwork().frame(minWidth: 86, maxWidth: .infinity).frame(height: 72)
                }
                VStack(alignment: .leading, spacing: 8) {
                    countyTitle
                    RadarArtwork().frame(width: 148, height: 78)
                }
            }
            Text(latest.map { "Latest wastewater sample · \(SampleDay.label($0))" } ?? "Awaiting wastewater samples")
                .font(.subheadline).foregroundStyle(.white.opacity(0.88))
            Label(service.isRefreshing ? "Refreshing" : "Cached on device",
                  systemImage: service.isRefreshing ? "arrow.triangle.2.circlepath" : "internaldrive")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(BugChaserPalette.countyBlue)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(BugChaserPalette.countyGreen, in: Capsule())
                .padding(.top, 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(BugChaserPalette.countyBlue)
        .clipShape(RoundedRectangle(cornerRadius: 21))
    }

    private var countyTitle: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.caption)
                Eyebrow(text: "Local illness radar")
            }
            .foregroundStyle(BugChaserPalette.radar)
            Text("Kern County")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

private struct PathogenCard: View {
    let series: PathogenSeries
    let measlesDay: MeaslesDay?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let p = series.pathogen
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) {
                    title
                    Spacer(minLength: 8)
                    badge
                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(BugChaserPalette.muted)
                }
                VStack(alignment: .leading, spacing: 7) { title; badge }
            }
            if let measlesDay {
                Text("CDC · Latest tested day · \(SampleDay.label(measlesDay.date))")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            } else if series.points.isEmpty {
                Text("No local wastewater data")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            } else {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(series.summary.trendLabel, systemImage: series.summary.direction?.symbol ?? "minus")
                            .font(.subheadline.weight(.semibold))
                        Text(series.isExample ? "No local samples" : "14-day change")
                            .font(.caption).foregroundStyle(BugChaserPalette.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 3)
                    if let end = series.points.last?.date, !typeSize.isAccessibilitySize {
                        let points = TrendAnalyzer.filter(series.points, timeframe: .quarter, ending: end)
                        let forecast = DiseaseForecaster.forecastWastewater(series.points)
                        let domainEnd = forecast?.endDate ?? end
                        let maxVal = max(points.map(\.perMillion).max() ?? 0,
                                         forecast?.points.map(\.upperPerMillion).max() ?? 0,
                                         0.01)
                        Chart {
                            if let forecast {
                                ForecastSignalPlot(forecast: forecast, showRegionAndBoundary: false, showConfidenceBand: true)
                                RuleMark(x: .value("Now", end))
                                    .foregroundStyle(BugChaserPalette.forecast.opacity(0.45))
                                    .lineStyle(StrokeStyle(lineWidth: 0.75, dash: [2, 2]))
                            }
                            SignalPlot(points: points, color: p.accent)
                        }
                            .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                            .chartXScale(domain: Timeframe.quarter.start(ending: end)...domainEnd)
                            .chartYScale(domain: 0...maxVal)
                            .frame(maxWidth: 165).frame(height: 35)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BugChaserPanel())
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        HStack(spacing: 8) {
            ReportIcon(symbol: series.pathogen.symbol)
            Text(series.pathogen.name).font(.headline.weight(.bold)).fixedSize()
        }
    }

    @ViewBuilder private var badge: some View {
        if let measlesDay {
            Text(measlesDay.resultLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(measlesDay.detected ? Pathogen.measles.accent : BugChaserPalette.ink)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background((measlesDay.detected ? Pathogen.measles.accent : BugChaserPalette.muted).opacity(0.12), in: Capsule())
        } else if !series.points.isEmpty {
            ActivityBadge(level: series.summary.activity, example: series.isExample)
        }
    }
}
