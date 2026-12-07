import Charts
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @Query(sort: \MeaslesDay.date) private var measlesDays: [MeaslesDay]
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.modelContext) private var context
    @State private var showingInfo = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    countyHeader
                    Text("Local surveillance").font(.title2.weight(.bold))
                        .padding(.top, 23).padding(.bottom, 12)

                    VStack(spacing: 10) {
                        pathogenLink(.measles)
                        NavigationLink {
                            ValleyFeverDetailView()
                        } label: {
                            ValleyFeverCard()
                        }
                        .buttonStyle(.plain)
                        ForEach(Pathogen.allCases.filter { $0 != .measles }) { pathogen in
                            pathogenLink(pathogen)
                        }
                    }
                    if let message = service.message {
                        Text(message)
                            .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                            .padding(.top, 12)
                    }
                    Button { showingInfo = true } label: {
                        Label("CDPH & CDC surveillance data", systemImage: "chart.bar.doc.horizontal")
                            .font(.footnote.weight(.medium)).foregroundStyle(BugChaserPalette.muted)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 20)
                }
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 24)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(BugChaserPalette.canvas)
            .foregroundStyle(BugChaserPalette.ink)
            .navigationTitle("Bug Chaser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 7) {
                        Image(systemName: "scope")
                            .font(.body.bold()).foregroundStyle(BugChaserPalette.pine)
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
            .refreshable { try? await service.refresh(into: context) }
            .sheet(isPresented: $showingInfo) { DataInfoSheet() }
        }
        .tint(BugChaserPalette.pine)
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
        let forest = Color(red: 0.07, green: 0.22, blue: 0.18)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.caption)
                Eyebrow(text: "Local illness radar")
            }
            .foregroundStyle(BugChaserPalette.lime)
            Text("Kern County")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
            Text(latest.map { "Latest wastewater sample · \(SampleDay.label($0))" } ?? "Awaiting wastewater samples")
                .font(.subheadline).foregroundStyle(.white.opacity(0.88))
            Label(service.isRefreshing ? "Refreshing" : "Cached on device",
                  systemImage: service.isRefreshing ? "arrow.triangle.2.circlepath" : "internaldrive")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(BugChaserPalette.lime)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.white.opacity(0.09), in: Capsule())
                .padding(.top, 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            ZStack {
                forest
                RadarArtwork()
                LinearGradient(stops: [.init(color: forest, location: 0.03),
                                       .init(color: forest.opacity(0.94), location: 0.4),
                                       .init(color: forest.opacity(0.02), location: 0.76)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 21))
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
                        Chart { SignalPlot(points: points, color: p.accent) }
                            .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                            .chartXScale(domain: Timeframe.quarter.start(ending: end)...end)
                            .chartYScale(domain: 0...max(points.map(\.perMillion).max() ?? 0, 0.01))
                            .frame(maxWidth: 165).frame(height: 35)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .modifier(BugChaserPanel())
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        HStack(spacing: 8) {
            PathogenIcon(pathogen: series.pathogen)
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
