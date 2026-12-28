import Charts
import SwiftData
import SwiftUI

struct PathogenDetailView: View {
    let pathogen: Pathogen
    @Query(sort: \SurveillanceRecord.sampleDate) private var records: [SurveillanceRecord]
    @Query(sort: \MeaslesDay.date) private var measlesDays: [MeaslesDay]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ReportTitle(pathogen.name)
                if pathogen == .measles, let latest = measlesDays.last {
                    MeaslesHistory(days: measlesDays, latest: latest,
                                   forecast: DiseaseForecaster.forecastMeasles(measlesDays))
                } else {
                    let series = PathogenSeries(pathogen, records: records)
                    if let end = series.points.last?.date {
                        if series.isExample {
                            Text("Example only. There are no usable Kern County samples for \(pathogen.name).")
                                .font(.subheadline.weight(.medium)).foregroundStyle(BugChaserPalette.muted)
                        }
                        ConcentrationHistory(series: series, end: end)
                    } else {
                        ContentUnavailableView {
                            Label("No local wastewater data", systemImage: "chart.xyaxis.line")
                        } description: {
                            Text("The saved CDPH data contains no Kern County measurements for \(pathogen.name). Local wastewater activity is unknown.")
                        } actions: {
                            if pathogen == .measles {
                                Link("CDPH measles case reports", destination: URL(string: "https://www.cdph.ca.gov/Pages/Measles.aspx")!)
                                    .foregroundStyle(BugChaserPalette.greenAccent)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 21).padding(.top, 8).padding(.bottom, 32)
            .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Kern County wastewater").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ConcentrationHistory: View {
    let series: PathogenSeries
    let end: Date
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var forecast: ConcentrationForecast?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            let wide = widthClass == .regular && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                              : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
            layout {
                ConcentrationChart(series: series, end: end, forecast: forecast)
                interpretation(series).frame(maxWidth: wide ? 255 : .infinity)
            }
            if let forecast {
                Divider()
                ForecastDisclaimer(methodology: forecast.methodology, example: series.isExample)
            }
        }
        .task(id: series.points) {
            let result = await Task.detached(priority: .userInitiated) { [points = series.points] in
                DiseaseForecaster.forecastWastewater(points)
            }.value
            if !Task.isCancelled { forecast = result }
        }
    }

    private func interpretation(_ series: PathogenSeries) -> some View {
        let summary = series.summary
        return VStack(alignment: .leading, spacing: 9) {
            Divider().padding(.bottom, 8)
            Text(series.isExample ? "About this example" : "Recent activity")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if let level = summary.activity {
                Text("The latest 7-day average is \(level.title.lowercased()) compared with \(series.isExample ? "earlier weeks in this example" : "this virus’s local history").")
            }
            if let direction = summary.direction {
                switch direction {
                case .rising:
                    Text(summary.percentChange == nil
                         ? "The latest 14-day average rose from zero in the previous 14 days."
                         : "The last 14 days averaged more than 15% above the previous 14 days.")
                case .falling: Text("The last 14 days averaged more than 15% below the previous 14 days.")
                case .steady: Text("The last two 14-day averages are within 15% of each other.")
                }
            } else {
                Text("A trend needs samples in each of two consecutive 14-day periods.")
            }
        }
        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ConcentrationChart: View {
    let series: PathogenSeries
    let end: Date
    let forecast: ConcentrationForecast?
    private var pathogen: Pathogen { series.pathogen }
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showForecast = true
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
        let forecast = showForecast ? self.forecast : nil
        let start = timeframe.start(ending: end)
        let points = TrendAnalyzer.filter(series.points, timeframe: timeframe, ending: end)
        let domainEnd = forecast?.endDate ?? end

        let inspectable: [InspectionPoint] = points.map(InspectionPoint.actual)
            + (forecast?.points.map(InspectionPoint.predicted) ?? [])
        let selected: InspectionPoint? = selectedDate.flatMap { date in
            inspectable.nearest(to: date, by: \.date)
        } ?? points.last.map(InspectionPoint.actual)

        let observedMax = points.map(\.perMillion).max() ?? 0
        let forecastMax = forecast?.points.map(\.upperPerMillion).max() ?? 0
        let yMax = max(max(observedMax, forecastMax) * 1.08, 0.01)

        VStack(alignment: .leading, spacing: 16) {
            if typeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 5) { activity; trend }
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .firstTextBaseline) { activity; Spacer(); trend }
                    .fixedSize(horizontal: false, vertical: true)
            }
            HistoryPicker(timeframe: $timeframe)
                .onChange(of: timeframe) { _, _ in selectedDate = nil }
            if let selected {
                let precision = selectedDate == nil ? 4 : 6
                let valueText = selected.perMillion.formatted(.number.precision(.significantDigits(1...precision)))
                let sampleLabel = series.isExample ? "Example" : (selectedDate == nil ? "Latest sample" : "Selected sample")
                VStack(alignment: .leading, spacing: 4) {
                    ReadingDate(label: selected.isPredicted ? "Forecast" : sampleLabel,
                                date: selected.date, forecast: selected.isPredicted)
                    HStack(alignment: .center, spacing: 12) {
                        ReportValue(value: selected.isPredicted ? "≈\(valueText)" : valueText, forecast: selected.isPredicted)
                            .accessibilityLabel(selected.isPredicted
                                ? "Predicted concentration \(selected.perMillion) per million PMMoV copies"
                                : "Actual concentration \(selected.perMillion) per million PMMoV copies")
                        if case .predicted(let fp) = selected {
                            let lo = fp.lowerPerMillion.formatted(.number.precision(.significantDigits(1...3)))
                            let hi = fp.upperPerMillion.formatted(.number.precision(.significantDigits(1...3)))
                            Spacer(minLength: 0)
                            Text("80% range\n\(lo)–\(hi)")
                                .font(.footnote.monospacedDigit()).multilineTextAlignment(.trailing)
                                .foregroundStyle(BugChaserPalette.muted)
                        }
                    }
                    Text("Viral copies per million PMMoV copies")
                        .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                }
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
                        .symbol(.circle)
                        .symbolSize(selected.isPredicted ? 56 : 48)
                    if selected.isPredicted {
                        PointMark(x: .value("Inspection date", selected.date),
                                  y: .value("Selected concentration", selected.perMillion))
                            .foregroundStyle(BugChaserPalette.canvas)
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
                        AxisValueLabel {
                            if timeframe == .year {
                                Text(date, format: .dateTime.month(.abbreviated).year(.twoDigits)).font(.caption2)
                            } else {
                                Text(SampleDay.label(date, year: false)).font(.caption2)
                            }
                        }
                    }
                }
            }
            .historySelection($selectedDate)
            .environment(\.timeZone, .gmt)
            .frame(height: 234)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("history.chart")
            .accessibilityLabel("\(pathogen.name) concentration chart\(forecast == nil ? "" : " with 6-month forecast"), \(timeframe.rawValue)")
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

            if self.forecast != nil {
                ForecastControl(showForecast: $showForecast, actualColor: pathogen.accent,
                                actualLabel: series.isExample ? "Example" : "Samples")
                    .onChange(of: showForecast) { _, _ in selectedDate = nil }
            }
            Text("Drag across the chart to inspect values.")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
            if !series.isExample, WastewaterActivity.targets[pathogen] != nil {
                ActivityComparisonChart(pathogen: pathogen, timeframe: timeframe)
            }
            if !series.isExample, let comparison = YearComparison(series.points, measure: .concentration) {
                HistoryReport(title: pathogen.name, region: "Kern County wastewater",
                              source: "CDPH · Cal-SuWers wastewater surveillance", comparison: comparison,
                              points: points.map { DailyPoint(date: $0.date, value: $0.perMillion) })
            }
        }
    }

    private var activity: some View {
        Text(series.summary.activity.map { "\($0.title) activity" } ?? "Limited history")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(series.isExample ? BugChaserPalette.muted : series.summary.activity?.color ?? BugChaserPalette.muted)
    }

    private var trend: some View {
        Text("\(series.summary.trendLabel) · 14 days")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(BugChaserPalette.ink)
    }
}

private struct MeaslesHistory: View {
    let days: [MeaslesDay]
    let latest: MeaslesDay
    let forecast: MeaslesForecast?
    @State private var showForecast = true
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
        let forecast = showForecast ? self.forecast : nil
        let domainEnd = forecast?.endDate ?? latest.date

        let inspectable: [MeaslesInspection] = visibleDays.map { .actual($0.date, $0.detected) }
            + (forecast?.points.map(MeaslesInspection.predicted) ?? [])
        let selected: MeaslesInspection = inspectionDate.flatMap { date in
            inspectable.nearest(to: date, by: \.date)
        } ?? .actual(latest.date, latest.detected)

        HistoryPicker(timeframe: $timeframe)
            .onChange(of: timeframe) { _, _ in inspectionDate = nil }

        VStack(alignment: .leading, spacing: 5) {
            let testedDay = inspectionDate == nil ? "Latest test" : "Selected test"
            ReadingDate(label: selected.isPredicted ? "Forecast" : testedDay, date: selected.date,
                        forecast: selected.isPredicted)
            switch selected {
            case .actual(_, let detected):
                ReportValue(value: detected ? "Detected" : "No detection")
                Text("Measles RNA in wastewater")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            case .predicted(let point):
                let pct = point.percent.formatted(.number.precision(.fractionLength(0...1)))
                let lo = point.lowerPercent.formatted(.number.precision(.fractionLength(0...1)))
                let hi = point.upperPercent.formatted(.number.precision(.fractionLength(0...1)))
                ReportValue(value: "≈\(pct)%", forecast: true)
                Text("Detection probability · 80% range \(lo)%–\(hi)%")
                    .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            }
        }

        VStack(alignment: .leading, spacing: 14) {
            Chart {
                if let forecast {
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
                            .foregroundStyle(BugChaserPalette.canvas)
                            .symbolSize(12)
                    }

                    RuleMark(x: .value("Forecast boundary", forecast.anchorDate))
                        .foregroundStyle(BugChaserPalette.forecast.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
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
                            Text("\(Int(v))%")
                                .font(.caption2)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                    if let date = tick.as(Date.self) {
                        AxisValueLabel {
                            if timeframe == .year {
                                Text(date, format: .dateTime.month(.abbreviated).year(.twoDigits)).font(.caption2)
                            } else {
                                Text(SampleDay.label(date, year: false)).font(.caption2)
                            }
                        }
                    }
                }
            }
            .historySelection($inspectionDate)
            .environment(\.timeZone, .gmt)
            .frame(height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("measles.chart")
            .accessibilityLabel("Measles wastewater detection history\(forecast == nil ? "" : " and 6-month probability forecast")")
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

            if self.forecast != nil {
                ForecastControl(showForecast: $showForecast, actualColor: Pathogen.measles.accent, actualLabel: "Tests")
                    .onChange(of: showForecast) { _, _ in inspectionDate = nil }
            }
            Text("Each dot is a tested day. Dots at 100% show detections. Drag to inspect a date.")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
        }
        let observations = days.map { DailyPoint(date: $0.date, value: $0.detected ? 1 : 0) }
        if let comparison = YearComparison(observations, measure: .detections) {
            HistoryReport(title: "Measles", region: "Kern County wastewater",
                          source: "CDC · National Wastewater Surveillance System", comparison: comparison,
                          points: observations.filter { $0.date >= start })
        }
        Divider()
        VStack(alignment: .leading, spacing: 9) {
            Text("Kern County wastewater").font(.headline)
            if let lastDetection = days.last(where: \.detected) {
                LabeledContent("Last detected", value: SampleDay.label(lastDetection.date))
            }
            Text("A detection means at least one reported sample that day tested positive for wild-type measles RNA. A negative result covers only the wastewater tested. Local infections can go undetected.")
                .foregroundStyle(BugChaserPalette.muted)
            Link("CDC wastewater data for measles", destination: CDCMeaslesClient.source)
                .foregroundStyle(BugChaserPalette.greenAccent)
            Link("CDPH measles case reports", destination: URL(string: "https://www.cdph.ca.gov/Pages/Measles.aspx")!)
                .foregroundStyle(BugChaserPalette.greenAccent)
        }
        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)

        if let forecast = self.forecast {
            Divider()
            ForecastDisclaimer(methodology: forecast.methodology)
        }
    }
}

private struct ActivityComparisonChart: View {
    typealias Area = WastewaterActivity.Area
    let pathogen: Pathogen
    let timeframe: Timeframe
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var selection: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let data = service.activity {
                let dates = data.weeks(for: pathogen, timeframe: timeframe)
                if let end = dates.last {
                    let date = selection.flatMap { dates.nearest(to: $0, by: \.self) } ?? end
                    Divider()
                    Text("Wastewater activity by area").font(.headline).accessibilityAddTraits(.isHeader)
                    ReadingDate(label: "Week ending", date: date)
                    ForEach(Area.allCases.reversed()) { area in
                        HStack {
                            Path { path in
                                path.move(to: CGPoint(x: 1, y: 4))
                                path.addLine(to: CGPoint(x: 29, y: 4))
                            }
                            .stroke(color(area), style: stroke(area)).frame(width: 30, height: 8)
                            Text(name(area))
                            Spacer()
                            Text(value(data, area, date)).monospacedDigit()
                        }
                        .font(.subheadline.weight(area == .kern ? .semibold : .regular))
                        .accessibilityElement(children: .combine)
                    }
                    plot(data, dates, date)
                        .chartXScale(domain: timeframe.start(ending: end)...end)
                    Text("Weekly median viral activity level across reporting sites. This index uses a different scale from the sample concentrations above.")
                        .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                    Link("CDC wastewater data", destination: URL(string: "https://data.cdc.gov/d/atcp-73re")!)
                        .font(.footnote.weight(.semibold)).foregroundStyle(BugChaserPalette.greenAccent)
                }
            }
        }
        .task(id: service.lastSyncedDate) { await service.loadActivity() }
        .onChange(of: timeframe) { _, _ in selection = nil }
    }

    private func plot(_ data: WastewaterActivity, _ dates: [Date], _ selected: Date) -> some View {
        Chart {
            RuleMark(x: .value("Week", selected)).foregroundStyle(BugChaserPalette.border)
            ForEach(Area.allCases) { area in
                ForEach(segments(data, area, dates), id: \.start) { segment in
                    ForEach(segment.points) { point in
                        marks(point, in: segment, area: area, selected: selected)
                    }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let day = value.as(Date.self) { Text(SampleDay.label(day, year: false)) }
                }
            }
        }
        .environment(\.timeZone, .gmt)
        .historySelection($selection)
        .frame(height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("activity.chart")
        .accessibilityLabel("\(pathogen.name) weekly wastewater activity")
        .accessibilityValue(([SampleDay.label(selected)] + Area.allCases.reversed().map {
            "\(name($0)) \(value(data, $0, selected))"
        }).joined(separator: ", "))
        .accessibilityAdjustableAction { direction in
            guard let index = dates.firstIndex(of: selected) else { return }
            switch direction {
            case .increment: selection = dates[min(index + 1, dates.count - 1)]
            case .decrement: selection = dates[max(index - 1, 0)]
            @unknown default: break
            }
        }
    }

    @ChartContentBuilder
    private func marks(_ point: DailyPoint, in segment: Segment, area: Area, selected: Date) -> some ChartContent {
        let x = PlottableValue<Date>.value("Week", point.date)
        let y = PlottableValue<Double>.value("Activity", point.value)
        LineMark(x: x, y: y, series: .value("Area", area.rawValue + SampleDay.iso(segment.start)))
            .foregroundStyle(color(area)).lineStyle(stroke(area))
        if point.date == selected || segment.points.count == 1 {
            PointMark(x: x, y: y).foregroundStyle(color(area)).symbolSize(CGFloat(area == .kern ? 44 : 22))
        }
    }

    private struct Segment {
        let start: Date
        var points: [DailyPoint]
    }

    private func segments(_ data: WastewaterActivity, _ area: Area, _ dates: [Date]) -> [Segment] {
        var result: [Segment] = []
        for date in dates {
            guard let value = data.reading(pathogen, area, date) else { continue }
            if result.last?.points.last?.date != SampleDay.offset(-7, from: date) {
                result.append(Segment(start: date, points: []))
            }
            result[result.count - 1].points.append(DailyPoint(date: date, value: value))
        }
        return result
    }

    private func value(_ data: WastewaterActivity, _ area: Area, _ date: Date) -> String {
        data.reading(pathogen, area, date)?.formatted(.number.precision(.fractionLength(2))) ?? "No report"
    }

    private func name(_ area: Area) -> String {
        switch area {
        case .kern: "Kern County"
        case .california: "California"
        case .national: "United States"
        }
    }

    private func color(_ area: Area) -> Color {
        switch area {
        case .kern: pathogen.accent
        case .california: BugChaserPalette.adaptive(0x856D96, 0xC3A7D4).opacity(contrast == .increased ? 1 : 0.82)
        case .national: BugChaserPalette.muted.opacity(contrast == .increased ? 1 : 0.74)
        }
    }

    private func stroke(_ area: Area) -> StrokeStyle {
        StrokeStyle(lineWidth: area == .kern ? 3 : 1.6, lineCap: .round, lineJoin: .round,
                    dash: area == .kern ? [] : area == .california ? [6, 4] : [1, 4])
    }
}
