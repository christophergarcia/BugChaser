import Charts
import SwiftData
import SwiftUI

private extension CDCRegionalFeed {
    var accent: Color { isEnteric ? BugChaserPalette.blueAccent : BugChaserPalette.greenAccent }
}

struct RegionalTrendRow: View {
    let feed: CDCRegionalFeed
    @Query private var weeks: [RegionalWeek]
    @Environment(\.dynamicTypeSize) private var typeSize

    init(feed: CDCRegionalFeed) {
        self.feed = feed
        _weeks = Query(feed.descriptor())
    }

    var body: some View {
        ReportRow {
            if let last = weeks.last {
                ReportSummary(title: feed.name, result: "\(last.formattedPercent) positive", color: feed.accent)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(feed.region) · \(feed.measure)")
                        Text("Week ending \(SampleDay.label(last.date))")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if typeSize <= .large {
                        Spacer(minLength: 0)
                        Chart(weeks.suffix(13)) { week in
                            BarMark(x: .value("Week", week.date), y: .value("Percent positive", week.percent))
                                .foregroundStyle(feed.accent.opacity(week.date == last.date ? 1 : 0.48))
                                .cornerRadius(2)
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden)
                        .frame(width: 88, height: 35).accessibilityHidden(true)
                    }
                }
            } else {
                Text(feed.name).reportName()
                Text("Awaiting \(feed.region) lab reports")
            }
        }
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
                ReportTitle(feed.name)
                if let latest = weeks.last {
                    HistoryPicker(timeframe: $timeframe)
                        .onChange(of: timeframe) { _, _ in selectedDate = nil }
                    let start = timeframe.start(ending: latest.date)
                    history(weeks.filter { $0.date >= start }, latest: latest, start: start)
                    let points = weeks.map { DailyPoint(date: $0.date, value: $0.percent) }
                    if let comparison = YearComparison(points, measure: .positivity) {
                        HistoryReport(title: feed.name, region: "\(feed.region) · \(feed.measure)",
                                      source: "CDC · NREVSS regional lab surveillance", comparison: comparison,
                                      points: points.filter { $0.date >= start })
                    }
                } else {
                    ContentUnavailableView("No regional reports", systemImage: "chart.bar")
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("About these results").font(.headline)
                    if feed.isEnteric {
                        Text("CDC reports a three-week moving average of the share of \(feed.name.lowercased()) tests that were positive at participating labs in the Western U.S.")
                    } else {
                        if feed == .rhinovirusEnterovirus {
                            Text("CDC combines rhinovirus and enterovirus in one weekly result. The data can’t show how many tests were positive for rhinovirus alone.")
                        } else if feed == .hmpv {
                            Text("This chart shows the percentage of human metapneumovirus (HMPV) tests that were positive each week.")
                        } else {
                            Text("This chart shows weekly respiratory adenovirus test positivity. Enteric adenovirus is reported separately.")
                        }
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
            }
            .padding(.horizontal, 21).padding(.top, 8).padding(.bottom, 30).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle(feed.region).navigationBarTitleDisplayMode(.inline)
    }

    private func history(_ visible: [RegionalWeek], latest: RegionalWeek, start: Date) -> some View {
        let selected = selectedDate.flatMap { date in
            visible.nearest(to: date, by: \.date)
        } ?? latest
        let prior = weeks.first { $0.date == SampleDay.offset(-7, from: selected.date) }

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                ReadingDate(label: "Week ending", date: selected.date)
                ReportValue(value: selected.formattedPercent)
                Text("Tests positive · \(feed.measure)")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            }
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
            .historySelection($selectedDate)
            .environment(\.timeZone, .gmt)
            .frame(height: 235)
            .padding(.top, 12)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("regional.chart")
            .accessibilityLabel("\(feed.name), \(feed.region), percent of tests positive")
            .accessibilityValue("\(selected.formattedPercent), week ending \(SampleDay.label(selected.date))")
            .accessibilityAdjustableAction { direction in
                guard let index = visible.firstIndex(of: selected) else { return }
                switch direction {
                case .increment: selectedDate = visible[min(index + 1, visible.count - 1)].date
                case .decrement: selectedDate = visible[max(0, index - 1)].date
                @unknown default: break
                }
            }
            Text("Drag across the bars to inspect a week.")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
    }
}
