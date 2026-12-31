import Charts
import SwiftUI

struct AgeIndicator: View {
    let age: ReportAge

    var body: some View {
        Label(age.label, systemImage: age.isOlder ? "clock.badge.exclamationmark" : "clock")
            .font(.caption.weight(.medium))
            .foregroundStyle(age.isOlder ? BugChaserPalette.forecast : BugChaserPalette.muted)
            .accessibilityLabel("Latest report, \(age.label)")
    }
}

struct HistoryReport: View {
    let title: String
    let region: String
    let source: String
    let comparison: YearComparison
    let points: [DailyPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Year-over-year comparison").font(.headline).accessibilityAddTraits(.isHeader)
            comparisonRows
            AgeIndicator(age: ReportAge(comparison.recent.date, monthly: comparison.measure == .cases))
            Divider()
            ReportShareButton(title: title) { artwork }
        }
        .reportCard()
    }

    private var comparisonRows: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(comparison.measure.description)
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
            reading(comparison.recent)
            if let prior = comparison.prior {
                reading(prior)
                if let difference = comparison.difference {
                    Text(difference).font(.subheadline.weight(.semibold))
                }
            } else {
                Text("No matching report for the previous year.")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                    .accessibilityIdentifier("comparison.missing")
            }
        }
    }

    private func reading(_ item: YearComparison.Reading) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(SampleDay.label(item.date)).fixedSize()
                Spacer(minLength: 10)
                Text(comparison.formatted(item)).fontWeight(.semibold).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(SampleDay.label(item.date))
                Text(comparison.formatted(item)).fontWeight(.semibold)
            }
        }
        .font(.subheadline.monospacedDigit())
        .accessibilityElement(children: .combine)
    }

    private var artwork: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(region).font(.headline)
            if let first = points.first, let last = points.last {
                Text("\(SampleDay.label(first.date)) – \(SampleDay.label(last.date))")
                    .foregroundStyle(BugChaserPalette.muted)
                Chart(points) { point in
                    if comparison.measure == .cases {
                        BarMark(x: .value("Cutoff", SampleDay.label(point.date)), y: .value("Cases", point.value))
                            .cornerRadius(4)
                    } else {
                        PointMark(x: .value("Date", point.date), y: .value("Reading", point.value))
                            .symbolSize(points.count > 100 ? 10 : 28)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel(collisionResolution: .greedy) {
                            if let date = value.as(Date.self) {
                                Text(SampleDay.label(date, year: false))
                            } else if let cutoff = value.as(String.self) {
                                Text(cutoff)
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .leading) }
                .foregroundStyle(BugChaserPalette.greenAccent)
                .environment(\.timeZone, .gmt)
                .frame(height: 190)
                Text(chartLabel).font(.footnote).foregroundStyle(BugChaserPalette.muted)
            }
            Divider()
            Text("Year-over-year comparison").font(.headline)
            comparisonRows
            Text(source).font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
    }

    private var chartLabel: String {
        switch comparison.measure {
        case .concentration: "Daily samples · copies per million PMMoV"
        case .detections: "Tested days · 1 detected, 0 no detection"
        case .positivity: "Positive tests (%)"
        case .cases: "Preliminary cases through each cutoff"
        }
    }
}

struct ReportShareButton<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var preview: ReportImage?
    @State private var failed = false

    private struct ReportImage: Identifiable {
        let id = UUID()
        let image: Image
        let title: String
    }

    var body: some View {
        Button(action: render) {
            Label("Share report", systemImage: "square.and.arrow.up")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BugChaserPalette.greenAccent)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("report.preview")
        .sheet(item: $preview) { report in
            NavigationStack {
                ScrollView {
                    report.image.resizable().scaledToFit()
                        .accessibilityLabel("\(report.title) report preview")
                        .accessibilityIdentifier("report.image")
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .padding()
                }
                .background(Color(uiColor: .secondarySystemBackground))
                .navigationTitle("Report preview").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { preview = nil } }
                }
                .safeAreaInset(edge: .bottom) {
                    ShareLink(item: report.image, preview: SharePreview(report.title, image: report.image)) {
                        Label("Share image", systemImage: "square.and.arrow.up")
                            .font(.headline).foregroundStyle(BugChaserPalette.canvas)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).tint(BugChaserPalette.greenAccent).padding().background(.bar)
                    .accessibilityIdentifier("report.share")
                }
            }
        }
        .alert("Couldn’t create report", isPresented: $failed) { Button("OK") {} }
    }

    // Render once on request. A fixed print layout keeps the image independent of screen size.
    @MainActor private func render() {
        let page = VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Bug Chaser", systemImage: "scope").font(.headline)
                    .foregroundStyle(BugChaserPalette.greenAccent)
                Spacer()
                Text("Created \(Date.now.formatted(date: .abbreviated, time: .omitted))").font(.footnote)
            }
            Text(title).font(.system(.largeTitle, design: .serif, weight: .bold))
            content()
        }
        .foregroundStyle(BugChaserPalette.ink)
        .padding(30).frame(width: 540, alignment: .leading)
        .background(BugChaserPalette.canvas)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        let renderer = ImageRenderer(content: page)
        renderer.scale = 3
        guard let image = renderer.uiImage else { failed = true; return }
        preview = ReportImage(image: Image(uiImage: image), title: title)
    }
}

struct MixArtwork: View {
    let mix: ReportMix
    let start: Date
    let end: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(mix.scope.title).font(.headline)
            if !mix.hidden.isEmpty { Text("Selected dashboard reports").font(.subheadline) }
            Text("\(SampleDay.label(start)) – \(SampleDay.label(end))")
            Text(mix.detectionsOnly ? "\(mix.total) detection days" : "\(mix.total) reports")
                .font(.title.bold())
            ForEach(mix.slices.filter { $0.count > 0 }) { slice in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(slice.series.name)
                        Spacer()
                        Text(slice.count.formatted()).bold().monospacedDigit()
                    }
                    GeometryReader { bounds in
                        Capsule().fill(BugChaserPalette.greenAccent)
                            .frame(width: bounds.size.width * slice.share)
                    }.frame(height: 9)
                }
            }
            Divider()
            Text("Counted once per disease per day. Reporting frequency varies by source.")
            Text("Bug Chaser · CDPH and CDC surveillance data")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
    }
}
