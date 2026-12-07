import Charts
import SwiftData
import SwiftUI

struct PathogenDetailView: View {
    let pathogen: Pathogen
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @State private var timeframe: Timeframe = .quarter
    @State private var selectedDate: Date?

    var body: some View {
        let series = PathogenSeries(pathogen, records: records)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    PathogenIcon(pathogen: pathogen)
                    Text(pathogen.name).font(.largeTitle.bold())
                }
                HStack {
                    ActivityBadge(level: series.summary.activity, example: series.isExample)
                    Spacer()
                    if let end = series.points.last?.date {
                        Text(SampleDay.label(end)).font(.subheadline).foregroundStyle(WatchPalette.muted)
                    }
                }
                if series.isExample {
                    Label("This example shows how a trend looks. The Kern feed has no usable observations for \(pathogen.name).",
                          systemImage: "info.circle")
                        .font(.subheadline).foregroundStyle(WatchPalette.muted)
                }
                Picker("Timeframe", selection: $timeframe) {
                    ForEach(Timeframe.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: timeframe) { _, _ in selectedDate = nil }

                if let end = series.points.last?.date {
                    historyChart(series, end: end)
                    interpretation(series)
                } else {
                    ContentUnavailableView("Awaiting samples", systemImage: "chart.xyaxis.line",
                                           description: Text("A chart will appear when local samples are available."))
                }
            }
            .padding(18).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(WatchPalette.canvas).foregroundStyle(WatchPalette.ink)
        .navigationTitle("Pathogen detail").navigationBarTitleDisplayMode(.inline)
    }

    private func historyChart(_ series: PathogenSeries, end: Date) -> some View {
        let start = timeframe.start(ending: end)
        let points = TrendAnalyzer.filter(series.points, timeframe: timeframe, ending: end)
        let selected = selectedDate.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? points.last

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow(text: selectedDate == nil ? "Latest sample" : "Selected sample")
                Spacer()
                if let selected { Text(SampleDay.label(selected.date)).font(.caption.monospacedDigit()) }
            }
            .foregroundStyle(WatchPalette.muted)
            if let selected {
                let precision = selectedDate == nil ? 4 : 9
                Text(selected.perMillion.formatted(.number.precision(.significantDigits(1...precision))))
                    .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                    .accessibilityLabel("Concentration \(selected.perMillion) per million PMMoV copies")
            }
            Text("Viral copies per million PMMoV copies")
                .font(.caption).foregroundStyle(WatchPalette.muted)
            Chart {
                SignalPlot(points: points, color: pathogen.accent)
                if let selected {
                    RuleMark(x: .value("Inspection date", selected.date))
                        .foregroundStyle(pathogen.accent.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    PointMark(x: .value("Inspection date", selected.date),
                              y: .value("Selected concentration", selected.perMillion))
                        .foregroundStyle(pathogen.accent).symbolSize(48)
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: 0...max((points.map(\.perMillion).max() ?? 0) * 1.08, 0.01))
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                    AxisGridLine(stroke: StrokeStyle(dash: [2, 4])).foregroundStyle(WatchPalette.border)
                    AxisValueLabel()
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    if let date = value.as(Date.self) {
                        AxisValueLabel { Text(SampleDay.label(date, year: false)).font(.caption2) }
                    }
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartGesture { proxy in
                DragGesture(minimumDistance: 0)
                    .onChanged { proxy.selectXValue(at: $0.location.x) }
            }
            .frame(height: 208)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(pathogen.name) concentration chart, \(timeframe.rawValue)")
            .accessibilityValue(selected.map { "\(SampleDay.label($0.date)), \($0.perMillion) copies per million PMMoV" } ?? "")
            .accessibilityAdjustableAction { direction in
                guard let selected, let index = points.firstIndex(of: selected) else { return }
                switch direction {
                case .increment: selectedDate = points[min(index + 1, points.count - 1)].date
                case .decrement: selectedDate = points[max(0, index - 1)].date
                @unknown default: break
                }
            }
            Label("Drag across the chart to inspect a sample.", systemImage: "hand.draw")
                .font(.footnote).foregroundStyle(WatchPalette.muted)
        }
        .padding(18).modifier(WatchPanel())
    }

    private func interpretation(_ series: PathogenSeries) -> some View {
        let summary = series.summary
        return VStack(alignment: .leading, spacing: 9) {
            Eyebrow(text: series.isExample ? "Reading this example" : "Reading the signal")
                .foregroundStyle(WatchPalette.muted)
            Label(summary.trendLabel, systemImage: summary.direction?.symbol ?? "minus")
                .font(.title3.bold()).foregroundStyle(pathogen.accent)
            if let level = summary.activity {
                Text("The latest 7-day average is \(level.title.lowercased()) compared with this virus’s local history.")
            }
            if let direction = summary.direction {
                switch direction {
                case .rising: Text("The last 14 days averaged higher than the previous 14. This can be an early sign of increasing circulation.")
                case .falling: Text("The last 14 days averaged lower than the previous 14, suggesting less virus is circulating in the sampled community.")
                case .steady: Text("The last two 14-day averages are within 15% of each other. The measured signal is holding relatively steady.")
                }
            } else {
                Text("A trend needs samples in each of two consecutive 14-day periods.")
            }
        }
        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).modifier(WatchPanel())
    }
}
