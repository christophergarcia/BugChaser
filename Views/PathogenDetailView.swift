import Charts
import SwiftData
import SwiftUI

struct PathogenDetailView: View {
    let pathogen: Pathogen
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @Query(sort: \MeaslesDay.date) private var measlesDays: [MeaslesDay]
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var timeframe: Timeframe = .quarter
    @State private var selectedDate: Date?

    private enum InspectionPoint: Equatable {
        case actual(DailyPoint)
        case predicted(ConcentrationForecastPoint)

        var date: Date {
            switch self {
            case .actual(let p): p.date
            case .predicted(let p): p.date
            }
        }

        var perMillion: Double {
            switch self {
            case .actual(let p): p.perMillion
            case .predicted(let p): p.perMillion
            }
        }

        var isPredicted: Bool {
            if case .predicted = self { return true }
            return false
        }
    }

    var body: some View {
        let series = PathogenSeries(pathogen, records: records)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    ReportIcon(symbol: pathogen.symbol)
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

                    let wide = widthClass == .regular && !typeSize.isAccessibilitySize
                    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                                      : AnyLayout(VStackLayout(spacing: 18))
                    layout {
                        historyChart(series, end: end)
                        interpretation(series).frame(maxWidth: wide ? 250 : .infinity)
                    }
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
            .padding(18).frame(maxWidth: 960).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Pathogen detail").navigationBarTitleDisplayMode(.inline)
    }

    private func historyChart(_ series: PathogenSeries, end: Date) -> some View {
        let start = timeframe.start(ending: end)
        let points = TrendAnalyzer.filter(series.points, timeframe: timeframe, ending: end)
        let forecast = DiseaseForecaster.forecastWastewater(series.points)
        let domainEnd = forecast?.endDate ?? end

        let inspectable: [InspectionPoint] = points.map(InspectionPoint.actual)
            + (forecast?.points.map(InspectionPoint.predicted) ?? [])
        let selected: InspectionPoint? = selectedDate.flatMap { date in
            inspectable.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? points.last.map(InspectionPoint.actual)

        let observedMax = points.map(\.perMillion).max() ?? 0
        let forecastMax = forecast?.points.map(\.upperPerMillion).max() ?? 0
        let yMax = max(max(observedMax, forecastMax) * 1.08, 0.01)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let selected, selected.isPredicted {
                    Text("PREDICTED · 6M FORECAST")
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(BugChaserPalette.forecast)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(BugChaserPalette.forecast.opacity(0.14), in: Capsule())
                } else {
                    Eyebrow(text: selectedDate == nil ? "Latest actual sample" : "Selected actual sample")
                }
                Spacer()
                if let selected { Text(SampleDay.label(selected.date)).font(.caption.monospacedDigit()) }
            }
            .foregroundStyle(BugChaserPalette.muted)

            if let selected {
                let precision = selectedDate == nil ? 4 : 6
                let valueText = selected.perMillion.formatted(.number.precision(.significantDigits(1...precision)))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(selected.isPredicted ? "~\(valueText)" : valueText)
                        .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                        .foregroundStyle(selected.isPredicted ? BugChaserPalette.forecast : BugChaserPalette.ink)
                    if case .predicted(let fp) = selected {
                        let lo = fp.lowerPerMillion.formatted(.number.precision(.significantDigits(1...3)))
                        let hi = fp.upperPerMillion.formatted(.number.precision(.significantDigits(1...3)))
                        Text("80% range: \(lo)–\(hi)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(BugChaserPalette.muted)
                    }
                }
                .accessibilityLabel(selected.isPredicted
                    ? "Predicted concentration \(selected.perMillion) per million PMMoV copies"
                    : "Actual concentration \(selected.perMillion) per million PMMoV copies")
            }

            Text("Viral copies per million PMMoV copies")
                .font(.caption).foregroundStyle(BugChaserPalette.muted)

            if forecast != nil {
                ForecastLegend(actualColor: pathogen.accent)
            }

            Chart {
                if let forecast {
                    ForecastSignalPlot(forecast: forecast)
                }
                SignalPlot(points: points, color: pathogen.accent)
                if let selected {
                    let markerColor = selected.isPredicted ? BugChaserPalette.forecast : pathogen.accent
                    RuleMark(x: .value("Inspection date", selected.date))
                        .foregroundStyle(markerColor.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    PointMark(x: .value("Inspection date", selected.date),
                              y: .value("Selected concentration", selected.perMillion))
                        .foregroundStyle(markerColor)
                        .symbol(selected.isPredicted ? .circle : .circle)
                        .symbolSize(selected.isPredicted ? 56 : 48)
                    if selected.isPredicted {
                        PointMark(x: .value("Inspection date", selected.date),
                                  y: .value("Selected concentration", selected.perMillion))
                            .foregroundStyle(BugChaserPalette.surface)
                            .symbolSize(20)
                    }
                }
            }
            .chartXScale(domain: start...domainEnd)
            .chartYScale(domain: 0...yMax)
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
            .frame(height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(pathogen.name) concentration chart with 6-month forecast, \(timeframe.rawValue)")
            .accessibilityValue(selected.map {
                let kind = $0.isPredicted ? "Predicted" : "Actual"
                return "\(kind), \(SampleDay.label($0.date)), \($0.perMillion) copies per million PMMoV"
            } ?? "")
            .accessibilityAdjustableAction { direction in
                guard let selected, let index = inspectable.firstIndex(of: selected) else { return }
                switch direction {
                case .increment: selectedDate = inspectable[min(index + 1, inspectable.count - 1)].date
                case .decrement: selectedDate = inspectable[max(0, index - 1)].date
                @unknown default: break
                }
            }

            Label("Drag across actual or forecast region to inspect values.", systemImage: "hand.draw")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)

            if let forecast {
                ForecastDisclaimer(methodology: forecast.methodology)
                    .padding(.top, 2)
            }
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

    private enum MeaslesInspection: Equatable {
        case actual(Date, Bool)
        case predicted(MeaslesForecastPoint)

        var date: Date {
            switch self {
            case .actual(let date, _): date
            case .predicted(let point): point.date
            }
        }

        var isPredicted: Bool {
            if case .predicted = self { return true }
            return false
        }
    }

    var body: some View {
        let start = timeframe.start(ending: latest.date)
        let visibleDays = days.filter { $0.date >= start }
        let forecast = DiseaseForecaster.forecastMeasles(days)
        let domainEnd = forecast?.endDate ?? latest.date

        let inspectable: [MeaslesInspection] = visibleDays.map { .actual($0.date, $0.detected) }
            + (forecast?.points.map(MeaslesInspection.predicted) ?? [])
        let selected: MeaslesInspection = inspectionDate.flatMap { date in
            inspectable.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? .actual(latest.date, latest.detected)

        Picker("Timeframe", selection: $timeframe) {
            ForEach(Timeframe.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: timeframe) { _, _ in inspectionDate = nil }

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if selected.isPredicted {
                    Text("PREDICTED · 6M FORECAST")
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(BugChaserPalette.forecast)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(BugChaserPalette.forecast.opacity(0.14), in: Capsule())
                } else {
                    Eyebrow(text: inspectionDate == nil ? "Latest actual tested day" : "Selected actual tested day")
                }
                Spacer()
                Text(SampleDay.label(selected.date)).font(.caption.monospacedDigit())
            }
            .foregroundStyle(BugChaserPalette.muted)

            switch selected {
            case .actual(_, let detected):
                Text(detected ? "Detected" : "No detection")
                    .font(.title2.bold())
            case .predicted(let point):
                let pct = point.percent.formatted(.number.precision(.fractionLength(0...1)))
                let lo = point.lowerPercent.formatted(.number.precision(.fractionLength(0...1)))
                let hi = point.upperPercent.formatted(.number.precision(.fractionLength(0...1)))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("~\(pct)% detection chance")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(BugChaserPalette.forecast)
                    Text("80% CI: \(lo)%–\(hi)%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(BugChaserPalette.muted)
                }
            }

            if forecast != nil {
                ForecastLegend(
                    actualColor: Pathogen.measles.accent,
                    actualLabel: "Actual tested days",
                    predictedLabel: "6M detection probability (80% CI)"
                )
            }

            Chart {
                if let forecast {
                    RectangleMark(xStart: .value("Forecast start", forecast.anchorDate),
                                  xEnd: .value("Forecast end", forecast.endDate))
                        .foregroundStyle(BugChaserPalette.forecastRegion.opacity(0.075))

                    let startPct = forecast.recentDetectionRate * 100
                    AreaMark(x: .value("Forecast date", forecast.anchorDate),
                             yStart: .value("Lower CI", startPct),
                             yEnd: .value("Upper CI", startPct),
                             series: .value("Series", "MeaslesBand"))
                        .foregroundStyle(BugChaserPalette.forecast.opacity(0.2))
                    ForEach(forecast.points) { point in
                        AreaMark(x: .value("Forecast date", point.date),
                                 yStart: .value("Lower CI", point.lowerPercent),
                                 yEnd: .value("Upper CI", point.upperPercent),
                                 series: .value("Series", "MeaslesBand"))
                            .foregroundStyle(BugChaserPalette.forecast.opacity(0.2))
                    }

                    let curve: [(date: Date, pct: Double)] = [(forecast.anchorDate, startPct)]
                        + forecast.points.map { ($0.date, $0.percent) }
                    ForEach(curve, id: \.date) { pt in
                        LineMark(x: .value("Forecast date", pt.date),
                                 y: .value("Predicted probability", pt.pct),
                                 series: .value("Series", "MeaslesPredicted"))
                            .foregroundStyle(BugChaserPalette.forecast)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 4]))
                    }

                    ForEach(forecast.points) { point in
                        PointMark(x: .value("Forecast date", point.date),
                                  y: .value("Predicted probability", point.percent))
                            .foregroundStyle(BugChaserPalette.forecast)
                            .symbolSize(34)
                        PointMark(x: .value("Forecast date", point.date),
                                  y: .value("Predicted probability", point.percent))
                            .foregroundStyle(BugChaserPalette.surface)
                            .symbolSize(12)
                    }

                    RuleMark(x: .value("Forecast boundary", forecast.anchorDate))
                        .foregroundStyle(BugChaserPalette.forecast.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, alignment: .trailing, spacing: 4) {
                            Text("6M forecast")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(BugChaserPalette.forecast)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(BugChaserPalette.surface.opacity(0.92), in: Capsule())
                                .overlay { Capsule().strokeBorder(BugChaserPalette.forecast.opacity(0.35), lineWidth: 0.75) }
                        }
                }

                ForEach(visibleDays) { day in
                    PointMark(x: .value("Sample date", day.date),
                              y: .value("Detection", day.detected ? 100.0 : 0.0))
                        .foregroundStyle(day.detected ? Pathogen.measles.accent : BugChaserPalette.muted)
                        .symbolSize(day.detected ? 44 : 26)
                }

                let markerColor = selected.isPredicted ? BugChaserPalette.forecast : Pathogen.measles.accent
                RuleMark(x: .value("Selected date", selected.date))
                    .foregroundStyle(markerColor.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            .chartXScale(domain: start...domainEnd)
            .chartYScale(domain: -8...112)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                    AxisGridLine(stroke: StrokeStyle(dash: [2, 4])).foregroundStyle(BugChaserPalette.border)
                    if let v = value.as(Double.self) {
                        AxisValueLabel {
                            Text(v == 100 ? "Detected (100%)" : (v == 0 ? "No det. (0%)" : "50%"))
                                .font(.caption2)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                    if let date = tick.as(Date.self) {
                        AxisValueLabel { Text(SampleDay.label(date, year: false)).font(.caption2) }
                    }
                }
            }
            .chartXSelection(value: $inspectionDate)
            .chartGesture { proxy in
                DragGesture(minimumDistance: 0).onChanged { proxy.selectXValue(at: $0.location.x) }
            }
            .frame(height: 175)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Measles wastewater detection history and 6-month probability forecast")
            .accessibilityValue({
                switch selected {
                case .actual(let date, let detected):
                    return "Actual, \(SampleDay.label(date)), \(detected ? "Detected" : "No detection")"
                case .predicted(let point):
                    let pct = point.percent.formatted(.number.precision(.fractionLength(0...1)))
                    return "Predicted, \(SampleDay.label(point.date)), \(pct) percent detection probability"
                }
            }())
            .accessibilityAdjustableAction { direction in
                guard let index = inspectable.firstIndex(of: selected) else { return }
                switch direction {
                case .increment: inspectionDate = inspectable[min(index + 1, inspectable.count - 1)].date
                case .decrement: inspectionDate = inspectable[max(0, index - 1)].date
                @unknown default: break
                }
            }

            Label("Solid dots are tested days. Dashed line projects 6-month detection probability.", systemImage: "hand.draw")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)

            if let forecast {
                ForecastDisclaimer(methodology: forecast.methodology)
                    .padding(.top, 2)
            }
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
