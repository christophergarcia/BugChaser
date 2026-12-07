import Charts
import SwiftData
import SwiftUI

struct PathogenDetailView: View {
    let pathogen: Pathogen
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @Query(sort: \MeaslesDay.date) private var measlesDays: [MeaslesDay]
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
                if pathogen == .measles, let latest = measlesDays.last {
                    MeaslesHistory(days: measlesDays, latest: latest)
                } else if let end = series.points.last?.date {
                    HStack {
                        ActivityBadge(level: series.summary.activity, example: series.isExample)
                        Spacer()
                        Text(SampleDay.label(end)).font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                    }
                    if series.isExample {
                        Label("This example shows how a trend looks. The Kern feed has no usable observations for \(pathogen.name).",
                              systemImage: "info.circle")
                            .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                    }
                    Picker("Timeframe", selection: $timeframe) {
                        ForEach(Timeframe.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: timeframe) { _, _ in selectedDate = nil }

                    historyChart(series, end: end)
                    interpretation(series)
                } else {
                    ContentUnavailableView {
                        Label("No local wastewater data", systemImage: "chart.xyaxis.line")
                    } description: {
                        Text("The saved CDPH data contains no Kern County measurements for \(pathogen.name). Local wastewater activity is unknown.")
                    } actions: {
                        if pathogen == .measles {
                            Link("CDPH measles case reports", destination: URL(string: "https://www.cdph.ca.gov/Pages/Measles.aspx")!)
                        }
                    }
                }
            }
            .padding(18).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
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
            .foregroundStyle(BugChaserPalette.muted)
            if let selected {
                let precision = selectedDate == nil ? 4 : 9
                Text(selected.perMillion.formatted(.number.precision(.significantDigits(1...precision))))
                    .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                    .accessibilityLabel("Concentration \(selected.perMillion) per million PMMoV copies")
            }
            Text("Viral copies per million PMMoV copies")
                .font(.caption).foregroundStyle(BugChaserPalette.muted)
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
                    AxisGridLine(stroke: StrokeStyle(dash: [2, 4])).foregroundStyle(BugChaserPalette.border)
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
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
        .padding(18).modifier(BugChaserPanel())
    }

    private func interpretation(_ series: PathogenSeries) -> some View {
        let summary = series.summary
        return VStack(alignment: .leading, spacing: 9) {
            Eyebrow(text: series.isExample ? "Reading this example" : "Reading the signal")
                .foregroundStyle(BugChaserPalette.muted)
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
        .padding(18).modifier(BugChaserPanel())
    }
}

private struct MeaslesHistory: View {
    let days: [MeaslesDay]
    let latest: MeaslesDay
    @State private var timeframe: Timeframe = .quarter
    @State private var inspectionDate: Date?

    var body: some View {
        let start = timeframe.start(ending: latest.date)
        let visibleDays = days.filter { $0.date >= start }
        let selected = inspectionDate.flatMap { date in
            visibleDays.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? latest

        Picker("Timeframe", selection: $timeframe) {
            ForEach(Timeframe.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: timeframe) { _, _ in inspectionDate = nil }

        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(text: inspectionDate == nil ? "Latest tested day" : "Selected tested day")
                .foregroundStyle(BugChaserPalette.muted)
            Text(selected.resultLabel).font(.title2.bold())
            Text(SampleDay.label(selected.date)).font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            Chart {
                ForEach(visibleDays) { day in
                    PointMark(x: .value("Sample date", day.date), y: .value("Result", day.resultLabel))
                        .foregroundStyle(day.detected ? Pathogen.measles.accent : BugChaserPalette.muted)
                }
                RuleMark(x: .value("Selected date", selected.date))
                    .foregroundStyle(Pathogen.measles.accent.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            .chartXScale(domain: start...latest.date)
            .chartYScale(domain: ["No detection", "Detected"])
            .chartYAxis { AxisMarks(position: .leading) }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { tick in
                    if let date = tick.as(Date.self) {
                        AxisValueLabel { Text(SampleDay.label(date, year: false)) }
                    }
                }
            }
            .chartXSelection(value: $inspectionDate)
            .chartGesture { proxy in
                DragGesture(minimumDistance: 0).onChanged { proxy.selectXValue(at: $0.location.x) }
            }
            .frame(height: 130)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Measles wastewater detection history")
            .accessibilityValue("\(SampleDay.label(selected.date)), \(selected.resultLabel)")
            .accessibilityAdjustableAction { direction in
                guard let index = visibleDays.firstIndex(where: { $0.date == selected.date }) else { return }
                switch direction {
                case .increment: inspectionDate = visibleDays[min(index + 1, visibleDays.count - 1)].date
                case .decrement: inspectionDate = visibleDays[max(index - 1, 0)].date
                @unknown default: break
                }
            }
            Text("Each dot is a tested day. Drag to inspect a result.")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
        .padding(18).modifier(BugChaserPanel())

        VStack(alignment: .leading, spacing: 9) {
            Text("Kern County wastewater").font(.headline)
            if let lastDetection = days.last(where: \.detected) {
                LabeledContent("Last detected", value: SampleDay.label(lastDetection.date))
            }
            Text("A detection means at least one reported sample that day tested positive for wild-type measles RNA. A negative result covers only the wastewater tested. Local infections can go undetected.")
                .foregroundStyle(BugChaserPalette.muted)
            Link("CDC wastewater data for measles", destination: CDCMeaslesClient.source)
            Link("CDPH measles case reports", destination: URL(string: "https://www.cdph.ca.gov/Pages/Measles.aspx")!)
        }
        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).modifier(BugChaserPanel())
    }
}
