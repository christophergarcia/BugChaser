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
    @Environment(\.displayScale) private var displayScale
    @State private var showingWatchlist = false
    @State private var scope = ReportMix.Scope.all
    @State private var editingDashboard = false
    @State private var showingRadar = OutbreakRadarView.previewing
    @State private var showingInfo = false
    @State private var preview: TrendPreview = .quarter

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let regular = widthClass == .regular
                let pathogens = service.dashboard.wastewater(in: records)
                let feeds = CDCRegionalFeed.allCases.filter { service.dashboard.shows($0.series) }
                let split = regular && !typeSize.isAccessibilitySize && !pathogens.isEmpty
                let columnWidth = min(460, geometry.size.width * 0.48)
                // Keep the card and its selection alive when enlarged text stacks the columns.
                let overview = ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        VStack(spacing: 10) {
                            dashboardActions
                            Button { showingRadar = true } label: {
                                HStack {
                                    Label("Outbreak Radar", systemImage: "dot.radiowaves.left.and.right")
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.bold())
                                }
                                .font(.headline).padding(.horizontal, 16).frame(minHeight: 48)
                                .background(BugChaserPalette.greenAccent.opacity(0.1), in: .rect(cornerRadius: 16))
                            }
                            .accessibilityIdentifier("dashboard.radar")
                        }
                        ReportMixCard(scope: $scope)
                            // Let the rounded edge extend five pixels past the visible W.
                            .padding(.leading, split ? 0 : 2.0 / 3.0)
                            .offset(x: split ? 0 : -5 / displayScale)
                        if !split && !pathogens.isEmpty {
                            trendsSection(pathogens, stacked: useStackedRows(width: geometry.size.width))
                        }
                        if service.dashboard.shows(.measles) || service.dashboard.shows(.valleyFever) {
                            localReports
                        }
                        if !feeds.isEmpty { regionalReports(feeds) }
                        syncFooter
                    }
                    .padding(.horizontal, regular ? 22 : 21)
                    .padding(.top, regular ? 22 : 8).padding(.bottom, 24)
                    .frame(maxWidth: split ? .infinity : 650)
                    .frame(maxWidth: .infinity)
                }
                let trends = ScrollView {
                    trendsSection(pathogens, stacked: useStackedRows(width: geometry.size.width - columnWidth))
                        .padding(22)
                }
                if #available(iOS 27.1, *), split, !geometry.reservedRegions(kind: .division).isEmpty {
                    ArrangementView { overview } secondary: { trends }
                        .arrangementViewStyle(.split)
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        overview.frame(width: split ? columnWidth : nil)
                        if split {
                            Divider()
                            trends
                        }
                    }
                    .frame(maxWidth: 1100).frame(maxWidth: .infinity)
                }
            }
            .background(BugChaserPalette.canvas)
            .foregroundStyle(BugChaserPalette.ink)
            .navigationTitle("Bug Chaser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingWatchlist = true } label: {
                        Image(systemName: service.watchlist.watched.isEmpty ? "star" : "star.fill")
                    }
                    .accessibilityLabel("Watchlist")
                }
                ToolbarItem(placement: .principal) {
                    dashboardTitle
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingInfo = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("Data and sync information")
                }
            }
            .toolbarBackground(BugChaserPalette.canvas, for: .navigationBar)
            .navigationDestination(isPresented: $showingRadar) { OutbreakRadarView() }
            .navigationDestination(for: Pathogen.self) { PathogenDetailView(pathogen: $0) }
            .navigationDestination(for: CDCRegionalFeed.self) { RegionalTrendDetail(feed: $0) }
            .refreshable { try? await service.refresh(into: context) }
            .onChange(of: service.watchlist.watched, initial: true) {
                service.updateWidgets(from: context)
            }
            .onOpenURL { url in
                guard url == WidgetSnapshot.link else { return }
                editingDashboard = false
                showingInfo = false
                showingWatchlist = true
            }
            .sheet(isPresented: $editingDashboard) {
                DashboardOptions(settings: service.dashboard)
            }
            .sheet(isPresented: $showingWatchlist) { WatchlistView(list: service.watchlist) }
            .sheet(isPresented: $showingInfo) { DataInfoSheet() }
        }
        .tint(BugChaserPalette.greenAccent)
    }

    private var dashboardTitle: some View {
        HStack(spacing: 8) {
            Image(systemName: "scope")
                .font(.system(size: 21, weight: .medium))
                .accessibilityHidden(true)
            Text("Bug Chaser")
                .font(.headline)
                .accessibilityIdentifier("dashboard.appName")
            Rectangle()
                .fill(BugChaserPalette.border)
                .frame(width: 1, height: 18)
                .accessibilityHidden(true)
            Text("Kern County")
                .font(.system(.headline, design: .serif, weight: .bold))
                .foregroundStyle(BugChaserPalette.ink)
                .accessibilityIdentifier("dashboard.county")
        }
        .foregroundStyle(BugChaserPalette.greenAccent)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityAddTraits(.isHeader)
    }

    private var sampleStatus: some View {
        let latest = [records.last(where: { !$0.isExample })?.sampleDate, measlesDays.last?.date].compactMap { $0 }.max()
        return VStack(spacing: 5) {
            Text(latest.map { "Latest wastewater sample · \(SampleDay.label($0))" } ?? "Awaiting wastewater samples")
                .font(.subheadline)
                .accessibilityIdentifier("dashboard.sampleDate")
            Group {
                if service.isRefreshing {
                    Text("Refreshing…")
                } else if service.lastRefreshFailed {
                    Text("Some reports couldn’t refresh. Showing saved data.")
                        .accessibilityIdentifier("dashboard.refreshFailed")
                } else {
                    Text("Saved on this device")
                }
            }
            .font(.footnote)
        }
        .multilineTextAlignment(.center)
    }

    private func useStackedRows(width: CGFloat) -> Bool {
        typeSize >= .xxLarge || width < (typeSize == .xLarge ? 392 : 375)
    }

    private var dashboardActions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                  : AnyLayout(HStackLayout())
        return layout {
            NavigationLink {
                SamplingMap(scope: $scope)
            } label: {
                Label("Site map", systemImage: "map").frame(minHeight: 44)
            }
            .accessibilityIdentifier("dashboard.map")
            if !typeSize.isAccessibilitySize { Spacer() }
            Button { editingDashboard = true } label: {
                Label("Customize", systemImage: "slider.horizontal.3").frame(minHeight: 44)
            }
            .accessibilityIdentifier("dashboard.customize")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(BugChaserPalette.greenAccent)
    }

    private func trendsSection(_ pathogens: [Pathogen], stacked: Bool) -> some View {
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeading("Wastewater")
            if preview == .forecast {
                Text("Each chart shows 90 days of samples and a dashed six-month forecast. Shading marks the 80% range.")
                    .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                    .padding(.top, 8)
            }
            if stacked {
                previewMenu
            } else {
                TrendColumns {
                    Text("Activity")
                } plot: {
                    previewMenu
                } trailing: {
                    Text("14-day change")
                }
                .font(.footnote)
                .foregroundStyle(BugChaserPalette.muted)
                .padding(.trailing, 16)
            }
            Divider()
            ForEach(pathogens) { pathogen in
                NavigationLink(value: pathogen) {
                    PathogenRow(series: PathogenSeries(pathogen, records: records), preview: preview, stacked: stacked)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dashboard.\(pathogen.rawValue)")
                Divider()
            }
        }
    }

    private var previewMenu: some View {
        Menu {
            Picker("Chart preview", selection: $preview) {
                ForEach(TrendPreview.allCases, id: \.self) { Text($0.rawValue) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(preview.rawValue)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .font(.footnote.weight(.semibold))
            .frame(minHeight: 44)
            .foregroundStyle(BugChaserPalette.greenAccent)
        }
        .accessibilityIdentifier("dashboard.preview")
        .accessibilityLabel("Chart preview")
        .accessibilityValue(preview.rawValue)
    }

    private var localReports: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading("Local reports").padding(.bottom, 5)
            if service.dashboard.shows(.measles) {
                NavigationLink(value: Pathogen.measles) {
                    ReportRow {
                        if let latest = measlesDays.last {
                            ReportSummary(title: "Measles", result: latest.resultLabel,
                                          color: latest.detected ? Pathogen.measles.accent : BugChaserPalette.ink)
                            Text("Wastewater test · \(SampleDay.label(latest.date))")
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("Measles").reportName()
                            Text(records.contains(where: { $0.pathogen == .measles })
                                 ? "View local wastewater samples" : "No local wastewater data")
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dashboard.measles")
                Divider()
            }
            if service.dashboard.shows(.valleyFever) {
                NavigationLink { ValleyFeverDetailView() } label: { ValleyFeverRow() }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.valleyFever")
                Divider()
            }
        }
    }

    private func regionalReports(_ feeds: [CDCRegionalFeed]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading("Regional lab trends").padding(.bottom, 5)
            ForEach(feeds) { feed in
                NavigationLink(value: feed) { RegionalTrendRow(feed: feed) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.\(feed.rawValue)")
                Divider()
            }
        }
    }

    private var syncFooter: some View {
        VStack(spacing: 8) {
            Button { showingInfo = true } label: {
                HStack {
                    Image(systemName: "info.circle")
                    Text("CDPH & CDC data and sync").fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(BugChaserPalette.greenAccent)
                .frame(minHeight: 44)
            }
            sampleStatus.fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(BugChaserPalette.muted)
        .frame(maxWidth: .infinity)
    }
}

private enum TrendPreview: String, CaseIterable {
    case month = "30 days", quarter = "90 days", year = "1 year", forecast = "Forecast"

    var timeframe: Timeframe {
        switch self {
        case .month: .month
        case .year: .year
        case .quarter, .forecast: .quarter
        }
    }
}

private struct TrendColumns<Leading: View, Plot: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var plot: () -> Plot
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            leading().frame(width: typeSize == .xLarge ? 122 : 110, alignment: .leading)
            plot().frame(maxWidth: .infinity)
            trailing().frame(width: typeSize == .xLarge ? 108 : 96, alignment: .trailing)
        }
    }
}

private struct PathogenRow: View {
    let series: PathogenSeries
    let preview: TrendPreview
    let stacked: Bool

    var body: some View {
        ReportRow {
            if let last = series.points.last {
                if stacked {
                    identity
                    Text("\(series.summary.trendLabel) over 14 days").foregroundStyle(BugChaserPalette.ink)
                    plot(ending: last.date).padding(.top, 8)
                } else {
                    TrendColumns {
                        identity
                    } plot: {
                        plot(ending: last.date)
                    } trailing: {
                        change
                    }
                }
            } else {
                Text(series.pathogen.name).reportName()
                Text("No local wastewater data")
            }
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(series.pathogen.name).reportName()
            ActivityLabel(level: series.summary.activity, example: series.isExample)
        }
    }

    private var change: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let change = series.summary.percentChange {
                Text(change / 100, format: .percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(BugChaserPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(series.summary.direction?.title ?? "Awaiting samples")
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(series.summary.percentChange == nil
                            ? series.summary.trendLabel : "\(series.summary.trendLabel) over 14 days")
    }

    @ViewBuilder private func plot(ending end: Date) -> some View {
        let points = TrendAnalyzer.filter(series.points, timeframe: preview.timeframe, ending: end)
        let color = series.isExample ? BugChaserPalette.muted : series.summary.activity?.color ?? series.pathogen.accent
        let start = preview.timeframe.start(ending: end)
        if preview == .forecast {
            ForecastPreview(points: series.points, observed: points, start: start, color: color)
        } else {
            // One path per series keeps long histories cheap during fast scrolling.
            let normalized = TrendAnalyzer.sparkline(points, start: start, end: end)
            Canvas { context, size in
                let width = max(size.width - 6, 0)
                let locations = normalized.map { point in
                    CGPoint(x: 3 + point.x * width, y: 4 + point.y * (size.height - 8))
                }
                guard let tip = locations.last else { return }
                var line = Path()
                line.addLines(locations)
                context.stroke(line, with: .color(color),
                               style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                context.fill(Path(ellipseIn: CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6)),
                             with: .color(color))
            }
            .frame(height: 40)
            .accessibilityHidden(true)
        }
    }
}

private struct ForecastPreview: View {
    let points: [DailyPoint]
    let observed: [DailyPoint]
    let start: Date
    let color: Color
    @State private var forecast: ConcentrationForecast?

    var body: some View {
        Group {
            if let forecast {
                Chart {
                    SignalPlot(points: observed, color: color)
                    ForecastSignalPlot(forecast: forecast)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                .chartXScale(domain: start...forecast.endDate)
                .accessibilityHidden(true)
            } else {
                Text("No forecast").font(.footnote)
            }
        }
        .frame(height: 40)
        .task(id: points) {
            let result = await Task.detached(priority: .userInitiated) { [points] in
                DiseaseForecaster.forecastWastewater(points)
            }.value
            if !Task.isCancelled { forecast = result }
        }
    }
}
