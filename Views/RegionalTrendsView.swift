import Charts
import SwiftData
import SwiftUI

private extension CDCRegionalFeed {
    var icon: String { self == .norovirus ? "chart.bar.doc.horizontal" : "nose.fill" }
    var accent: Color { self == .norovirus ? BugChaserPalette.blueAccent : BugChaserPalette.greenAccent }
}

struct RegionalTrendCard: View {
    let feed: CDCRegionalFeed
    @Query private var weeks: [RegionalWeek]
    @Environment(\.dynamicTypeSize) private var typeSize

    init(feed: CDCRegionalFeed) {
        self.feed = feed
        _weeks = Query(feed.descriptor())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ReportIcon(symbol: feed.icon)
                Text(feed.name).font(.headline.bold()).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(BugChaserPalette.muted)
            }
            if let last = weeks.last {
                Text("\(feed.region) · Week ending \(SampleDay.label(last.date))")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(last.formattedPercent) positive").font(.subheadline.weight(.semibold))
                        Text(feed.measure).font(.caption).foregroundStyle(BugChaserPalette.muted)
                    }
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize {
                        Chart(weeks.suffix(13)) { week in
                            BarMark(x: .value("Week", week.date), y: .value("Percent positive", week.percent))
                                .foregroundStyle(feed.accent.opacity(week.date == last.date ? 1 : 0.55))
                                .cornerRadius(2)
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden)
                        .frame(maxWidth: 150).frame(height: 36).accessibilityHidden(true)
                    }
                }
            } else {
                Text("Awaiting \(feed.region) lab reports").font(.subheadline)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BugChaserPanel())
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct RegionalTrendDetail: View {
    let feed: CDCRegionalFeed
    @Query private var weeks: [RegionalWeek]
    @State private var timeframe: Timeframe = .quarter
    @State private var selectedDate: Date?

    init(feed: CDCRegionalFeed) {
        self.feed = feed
        _weeks = Query(feed.descriptor())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(feed.region, systemImage: "map").font(.subheadline.weight(.semibold))
                        .foregroundStyle(BugChaserPalette.greenAccent)
                    Text(feed.name).font(.largeTitle.bold())
                }
                if let latest = weeks.last {
                    Picker("Timeframe", selection: $timeframe) {
                        ForEach(Timeframe.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: timeframe) { _, _ in selectedDate = nil }
                    let start = timeframe.start(ending: latest.date)
                    history(weeks.filter { $0.date >= start }, latest: latest, start: start)
                } else {
                    ContentUnavailableView("No regional reports", systemImage: "chart.bar")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("About these results").font(.headline)
                    if feed == .norovirus {
                        Text("CDC reports a three-week moving average of the share of norovirus tests that were positive at participating labs in the Western U.S.")
                    } else {
                        Text("CDC combines rhinovirus and enterovirus in one weekly result. The data can’t show how many tests were positive for rhinovirus alone.")
                        Text("HHS Region 9 includes California, Arizona, Hawaii, Nevada and Pacific jurisdictions.")
                    }
                    Text("These percentages describe tests across the region. They can’t tell us how many people in Kern County are sick. Recent reports may change.")
                    Link(destination: feed.source) {
                        Label("View CDC lab data", systemImage: "arrow.up.right.square")
                            .fontWeight(.semibold).foregroundStyle(BugChaserPalette.greenAccent)
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).modifier(BugChaserPanel())
            }
            .padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Regional lab trends").navigationBarTitleDisplayMode(.inline)
    }

    private func history(_ visible: [RegionalWeek], latest: RegionalWeek, start: Date) -> some View {
        let selected = selectedDate.flatMap { date in
            visible.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? latest
        let prior = weeks.first { $0.date == SampleDay.offset(-7, from: selected.date) }

        return VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: "Tests positive · \(feed.measure)").foregroundStyle(BugChaserPalette.muted)
            Text(selected.formattedPercent).font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit().foregroundStyle(feed.accent)
            Text("Week ending \(SampleDay.label(selected.date))").font(.subheadline.weight(.semibold))
            if let prior {
                let change = (selected.percent - prior.percent).formatted(.number.precision(.fractionLength(2))
                    .sign(strategy: .always(includingZero: false)))
                Text("\(change) percentage points from prior week")
                    .font(.footnote).foregroundStyle(BugChaserPalette.muted)
            }
            Chart(visible) { week in
                BarMark(x: .value("Week ending", week.date), y: .value("Positive", week.percent / 100))
                    .foregroundStyle(feed.accent.opacity(week.date == selected.date ? 1 : 0.48))
                    .cornerRadius(3)
            }
            .chartXScale(domain: SampleDay.offset(-3, from: start)...SampleDay.offset(4, from: latest.date))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) { Text(SampleDay.label(date, year: false)) }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { _ in
                AxisGridLine()
                AxisValueLabel(format: FloatingPointFormatStyle<Double>.Percent.percent)
            } }
            .chartXSelection(value: $selectedDate)
            .environment(\.timeZone, .gmt)
            .frame(height: 210)
            .accessibilityLabel("\(feed.name), \(feed.region), percent of tests positive")
            Text("Drag across the bars to inspect a week.")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
        .padding(18).modifier(BugChaserPanel())
    }
}
