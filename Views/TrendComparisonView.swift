import Charts
import SwiftData
import SwiftUI

struct TrendComparisonView: View {
    typealias Series = ReportMix.Series
    let preferred: Series?
    @Environment(\.modelContext) private var context
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var history: ComparisonHistory?
    @State private var failed = false
    @State private var first: Series = .covid19
    @State private var second: Series = .influenzaA
    @State private var timeframe = Timeframe.quarter
    @State private var yearsBack = 0
    @State private var comparison: TrendComparison?
    @State private var selected: Date?

    var body: some View {
        GeometryReader { geometry in
            if failed {
                ContentUnavailableView {
                    Label("Couldn’t load reports", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try again", action: load)
                }
            } else if let history {
                if history.available.count >= 2, let comparison {
                    let columns = geometry.size.width >= 380 && typeSize <= .xLarge
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            controls(comparison)
                            let layout = columns ? AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                                                 : AnyLayout(VStackLayout(spacing: 16))
                            layout {
                                panel(comparison, 0, $first, history.available, columns)
                                panel(comparison, 1, $second, history.available, columns)
                            }
                            cursor(comparison)
                            Text("Both charts end on the newest report for either disease. Each has its own scale. Only observed reports are shown.")
                            if yearsBack > 0 {
                                Text("Earlier dates line up by month and day. Valley fever uses matching month ends. Regional labs shift by 52 weeks per year to match weekdays.")
                            }
                        }
                        .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                        .padding(14).frame(maxWidth: 1050).frame(maxWidth: .infinity)
                    }
                } else {
                    ContentUnavailableView("More history needed", systemImage: "chart.xyaxis.line",
                                           description: Text("Refresh data to compare two diseases with observed reports."))
                }
            } else {
                ProgressView("Loading reports").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Compare trends").navigationBarTitleDisplayMode(.inline)
        .background(BugChaserPalette.canvas)
        .task(id: service.isRefreshing) {
            if history == nil || !service.isRefreshing { load() }
        }
        .onChange(of: first, rebuild)
        .onChange(of: second, rebuild)
        .onChange(of: timeframe, rebuild)
        .onChange(of: yearsBack, rebuild)
    }

    // Keep the two calendar-aligned layers stable while the cursor moves.
    private func rebuild() {
        selected = nil
        guard let history else { return }
        comparison = TrendComparison(values: history.values, first: first, second: second,
                                     timeframe: timeframe, yearsBack: yearsBack)
    }

    private func load() {
        do {
            let next = try ComparisonHistory(context: context)
            let choices = next.available
            if history == nil, let preferred, choices.contains(preferred) { first = preferred }
            if !choices.contains(first), let fallback = choices.first { first = fallback }
            if second == first || !choices.contains(second),
               let other = choices.first(where: { $0 != first }) { second = other }
            history = next
            rebuild()
            failed = false
        } catch { failed = true }
    }

    private func controls(_ comparison: TrendComparison) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(SampleDay.label(comparison.range.lowerBound)) – \(SampleDay.label(comparison.range.upperBound))")
                .font(.headline).foregroundStyle(BugChaserPalette.ink)
            HistoryPicker(timeframe: $timeframe)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                    : AnyLayout(HStackLayout())
            layout {
                Label("Seasonal overlay", systemImage: "calendar")
                    .font(.subheadline.bold()).foregroundStyle(BugChaserPalette.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                Menu {
                    Picker("Seasonal overlay", selection: $yearsBack) {
                        Text("Off").tag(0)
                        Text("1 year ago").tag(1)
                        Text("2 years ago").tag(2)
                        Text("3 years ago").tag(3)
                    }
                } label: {
                    HStack {
                        Text(yearsBack == 0 ? "Off" : yearsBack == 1 ? "1 year ago" : "\(yearsBack) years ago")
                        Image(systemName: "chevron.up.chevron.down")
                    }.frame(minHeight: 44).font(.subheadline.weight(.medium))
                }
                .accessibilityIdentifier("compare.overlay")
            }
        }
    }

    private func panel(_ comparison: TrendComparison, _ index: Int, _ selection: Binding<Series>,
                       _ choices: [Series], _ columns: Bool) -> some View {
        let data = comparison.panels[index]
        let other = index == 0 ? second : first
        return VStack(alignment: .leading, spacing: 8) {
            Menu {
                Picker("Disease", selection: selection) {
                    ForEach(choices.filter { $0 != other }) { key in
                        Text(key.name).tag(key)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(data.series.name).font(.headline).multilineTextAlignment(.leading)
                        .lineLimit(columns ? 2 : nil).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .foregroundStyle(BugChaserPalette.greenAccent).frame(minHeight: 44)
            }
            .accessibilityLabel(index == 0 ? "First disease" : "Second disease")
            .accessibilityValue(data.series.name)
            .accessibilityIdentifier("compare.disease.\(index)")
            if columns {
                Text(data.units).font(.caption).lineLimit(3, reservesSpace: true).minimumScaleFactor(0.8)
            } else {
                Text(data.units).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            ComparisonPlot(data: data, range: comparison.range, selection: Binding(
                get: { selected },
                set: { day in selected = day.flatMap { comparison.dates.nearest(to: $0, by: \.self) } }
            ))
            .accessibilityIdentifier("compare.plot.\(index)")
            reading(data, earlier: false)
            if yearsBack > 0 {
                Divider()
                reading(data, earlier: true)
            }
        }
        .reportCard()
    }

    private func reading(_ data: TrendComparison.Panel, earlier: Bool) -> some View {
        let points = earlier ? data.earlier : data.current
        let point = selected.map { date in points.first { $0.position == date } } ?? points.last
        let title = earlier ? (yearsBack == 1 ? "1 year ago" : "\(yearsBack) years ago") : "Selected period"
        return VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: earlier ? "diamond.fill" : "circle.fill")
                .font(.caption.bold())
                .foregroundStyle(earlier ? BugChaserPalette.blueAccent : BugChaserPalette.greenAccent)
            if let point {
                Text(data.formatted(point.observation.value)).font(.headline.monospacedDigit())
                    .foregroundStyle(BugChaserPalette.ink)
                Text(SampleDay.label(point.observation.date)).font(.caption)
            } else {
                Text(points.isEmpty ? "No reports in this period" : "No report on this date")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { direction in
            guard let latest = points.last else { return }
            let date = selected ?? latest.position
            switch direction {
            case .increment: selected = points.first { $0.position > date }?.position ?? date
            case .decrement: selected = points.last { $0.position < date }?.position ?? date
            @unknown default: break
            }
        }
        .accessibilityIdentifier("compare.\(data.series.rawValue).\(earlier ? "earlier" : "current")")
    }

    @ViewBuilder
    private func cursor(_ comparison: TrendComparison) -> some View {
        if let selected {
            HStack {
                Text(SampleDay.label(selected)).font(.subheadline.bold())
                Spacer()
                Button("Reset") { self.selected = nil }.frame(minHeight: 44)
            }
        } else {
            Text("Showing each period’s latest report. Tap or drag either chart to inspect the same date on both.")
        }
    }
}

private struct ComparisonPlot: View {
    let data: TrendComparison.Panel
    let range: ClosedRange<Date>
    @Binding var selection: Date?

    var body: some View {
        let points = data.current + data.earlier
        let high = points.map(\.observation.value).max() ?? 0
        let limit = data.series == .measles || high == 0 ? 1 : high * 1.08
        Chart {
            layer(data.earlier, prior: true)
            layer(data.current, prior: false)
            if let selection {
                RuleMark(x: .value("Selected date", selection))
                    .foregroundStyle(BugChaserPalette.ink).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: range)
        .chartYScale(domain: 0...limit)
        .chartYAxis {
            if data.series == .measles {
                AxisMarks(values: [0.0, 1.0]) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(value.as(Double.self) == 1 ? "Yes" : "No") }
                }
            } else {
                AxisMarks(values: .automatic(desiredCount: 3))
            }
        }
        .chartXAxis {
            AxisMarks(values: [range.lowerBound, range.upperBound]) { tick in
                if let date = tick.as(Date.self) {
                    AxisValueLabel(anchor: date == range.lowerBound ? .topLeading : .topTrailing) {
                        Text(SampleDay.label(date, year: false))
                    }
                }
            }
        }
        .frame(height: 156)
        .overlay {
            if points.isEmpty { Text("No reports").font(.caption) }
        }
        .historySelection($selection)
        .accessibilityLabel("\(data.series.name), \(data.units)")
    }

    @ChartContentBuilder
    private func layer(_ points: [TrendComparison.Point], prior: Bool) -> some ChartContent {
        let color = prior ? BugChaserPalette.blueAccent : BugChaserPalette.greenAccent
        let discrete = data.series == .measles || data.series == .valleyFever
        let counts = Dictionary(grouping: points, by: \.segment).mapValues(\.count)
        ForEach(points) { point in
            let x = PlottableValue<Date>.value("Date", point.position)
            let y = PlottableValue<Double>.value("Reading", point.observation.value)
            if !discrete {
                LineMark(x: x, y: y, series: .value("Segment", "\(prior)-\(point.segment)"))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: prior ? [5, 3] : []))
                    .foregroundStyle(color)
                    .accessibilityLabel(SampleDay.label(point.observation.date))
                    .accessibilityValue(data.formatted(point.observation.value))
            }
            if discrete || points.count <= 30 || counts[point.segment] == 1 || point.position == selection {
                PointMark(x: x, y: y)
                    .symbol(prior ? .diamond : .circle)
                    .symbolSize(point.position == selection ? 64 : prior ? 38 : 18)
                    .foregroundStyle(color)
                    .accessibilityLabel(SampleDay.label(point.observation.date))
                    .accessibilityValue(data.formatted(point.observation.value))
            }
        }
    }
}
