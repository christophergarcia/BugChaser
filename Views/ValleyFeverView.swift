import Charts
import SwiftData
import SwiftUI

struct ValleyFeverCard: View {
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var reports: [ValleyFeverReport]

    var body: some View {
        let forecast = DiseaseForecaster.forecastValleyFever(reports)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(BugChaserPalette.pine)
                    .frame(width: 32, height: 32)
                    .background(BugChaserPalette.pine.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("Valley fever").font(.headline.bold())
                Spacer(minLength: 4)
                Text("Reported cases")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(BugChaserPalette.muted.opacity(0.12), in: Capsule())
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(BugChaserPalette.muted)
            }
            if let current = reports.first {
                if let count = current.cases {
                    Text("\(count) cases year to date")
                        .font(.subheadline.weight(.semibold))
                    Text("Preliminary through \(SampleDay.label(current.cutoff))")
                        .font(.caption).foregroundStyle(BugChaserPalette.muted)
                } else {
                    Text("Count unavailable through \(SampleDay.label(current.cutoff))").font(.subheadline)
                }
                if let prior = current.priorYear(in: reports), let count = prior.cases {
                    let year = String(SampleDay.calendar.component(.year, from: prior.cutoff))
                    Text("\(count) over the same period in \(year)")
                        .font(.caption).foregroundStyle(BugChaserPalette.muted)
                }
                if let forecast {
                    Text("6M forecast: ~\(forecast.projectedSixMonthTotal.formatted()) projected cases")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(BugChaserPalette.forecast)
                }
            } else {
                Text("No saved Kern County case reports").font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BugChaserPanel())
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct ValleyFeverDetailView: View {
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var reports: [ValleyFeverReport]
    @State private var selectedLabel: String?

    private enum SelectionItem: Equatable {
        case actual(ValleyFeverObservedBar)
        case predicted(ValleyFeverForecastPoint)

        var label: String {
            switch self {
            case .actual(let bar): bar.label
            case .predicted(let point): point.monthLabel
            }
        }

        var isPredicted: Bool {
            if case .predicted = self { return true }
            return false
        }
    }

    var body: some View {
        let forecast = DiseaseForecaster.forecastValleyFever(reports)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Valley fever").font(.largeTitle.bold())
                if let current = reports.first {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Kern County · Reported cases")
                            .foregroundStyle(BugChaserPalette.muted)
                        Text(current.cases?.formatted() ?? "Count unavailable")
                            .font(.largeTitle.bold().monospacedDigit())
                        Text("Preliminary year-to-date total through \(SampleDay.label(current.cutoff))")
                            .font(.subheadline)
                        if let prior = current.priorYear(in: reports),
                           let change = current.change(from: prior) {
                            let percent = abs(change).formatted(.percent.precision(.fractionLength(0...1)))
                            let year = String(SampleDay.calendar.component(.year, from: prior.cutoff))
                            Text(change == 0 ? "Same count as this period in \(year)." :
                                    "\(percent) \(change > 0 ? "higher" : "lower") than the same period in \(year).")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18).modifier(BugChaserPanel())

                    if let forecast {
                        forecastPanel(forecast)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Year-to-date totals").font(.headline)
                        ForEach(reports) { report in
                            LabeledContent("Through \(SampleDay.label(report.cutoff))",
                                           value: report.cases?.formatted() ?? "Unavailable")
                        }
                    }
                    .font(.subheadline).padding(18).modifier(BugChaserPanel())
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("About these reports").font(.headline)
                    Text("CDPH updates these cumulative counts monthly. They include confirmed, probable, and suspect cases of Valley fever among Kern County residents. Counts may change as reports are reviewed.")
                    Link("CDPH preliminary Valley fever data", destination: ValleyFeverClient.source)
                }
                .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).modifier(BugChaserPanel())
            }
            .padding(18).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Reported cases").navigationBarTitleDisplayMode(.inline)
    }

    private func forecastPanel(_ forecast: ValleyFeverForecast) -> some View {
        let items: [SelectionItem] = forecast.observedBars.map(SelectionItem.actual)
            + forecast.points.map(SelectionItem.predicted)
        let selected: SelectionItem? = selectedLabel.flatMap { lbl in
            items.first { $0.label == lbl }
        } ?? forecast.observedBars.last.map(SelectionItem.actual)

        let maxActual = forecast.observedBars.map(\.monthlyAverage).max() ?? 0
        let maxPredicted = forecast.points.map(\.upperCases).max() ?? 0
        let yMax = max(max(maxActual, maxPredicted) * 1.12, 10)
        let firstForecastLabel = forecast.points.first?.monthLabel
        let lastForecastLabel = forecast.points.last?.monthLabel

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
                    Eyebrow(text: "Actual YTD monthly pace vs. 6M forecast")
                }
                Spacer()
                if let selected {
                    Text(selected.label).font(.caption.monospacedDigit())
                }
            }
            .foregroundStyle(BugChaserPalette.muted)

            if let selected {
                switch selected {
                case .actual(let bar):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(Int(bar.monthlyAverage.rounded()).formatted()) cases/mo")
                            .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("(\(bar.ytdCases.formatted()) YTD · \(bar.elapsedMonths) mo)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(BugChaserPalette.muted)
                    }
                case .predicted(let point):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("~\(Int(point.predictedCases.rounded()).formatted()) cases")
                            .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                            .foregroundStyle(BugChaserPalette.forecast)
                        Text("80% range: \(Int(point.lowerCases.rounded()).formatted())–\(Int(point.upperCases.rounded()).formatted())")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(BugChaserPalette.muted)
                    }
                }
            }

            Text("Projected 6-month total: ~\(forecast.projectedSixMonthTotal.formatted()) cases (80% range: \(forecast.projectedSixMonthLower.formatted())–\(forecast.projectedSixMonthUpper.formatted()))")
                .font(.caption.weight(.medium))
                .foregroundStyle(BugChaserPalette.muted)

            ForecastLegend(
                actualColor: BugChaserPalette.pine,
                actualLabel: "Actual YTD avg/mo",
                predictedLabel: "6M predicted/mo (80% range)"
            )

            Chart {
                if let firstForecastLabel, let lastForecastLabel {
                    RectangleMark(xStart: .value("Forecast start", firstForecastLabel),
                                  xEnd: .value("Forecast end", lastForecastLabel))
                        .foregroundStyle(BugChaserPalette.forecastRegion.opacity(0.08))
                }

                ForEach(forecast.observedBars) { bar in
                    BarMark(x: .value("Period", bar.label),
                            y: .value("Cases per month", bar.monthlyAverage))
                        .foregroundStyle(BugChaserPalette.pine.opacity(selected?.label == bar.label ? 1.0 : 0.78))
                        .cornerRadius(5)
                }

                ForEach(forecast.points) { point in
                    AreaMark(x: .value("Period", point.monthLabel),
                             yStart: .value("Lower bound", point.lowerCases),
                             yEnd: .value("Upper bound", point.upperCases),
                             series: .value("Series", "VFBand"))
                        .foregroundStyle(BugChaserPalette.forecast.opacity(0.2))
                }

                ForEach(forecast.points) { point in
                    LineMark(x: .value("Period", point.monthLabel),
                             y: .value("Predicted cases", point.predictedCases),
                             series: .value("Series", "VFPredicted"))
                        .foregroundStyle(BugChaserPalette.forecast)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 4]))

                    PointMark(x: .value("Period", point.monthLabel),
                              y: .value("Predicted cases", point.predictedCases))
                        .foregroundStyle(BugChaserPalette.forecast)
                        .symbolSize(selected?.label == point.monthLabel ? 64 : 40)
                    PointMark(x: .value("Period", point.monthLabel),
                              y: .value("Predicted cases", point.predictedCases))
                        .foregroundStyle(BugChaserPalette.surface)
                        .symbolSize(selected?.label == point.monthLabel ? 24 : 14)
                }

                if let firstForecastLabel {
                    RuleMark(x: .value("Forecast boundary", firstForecastLabel))
                        .foregroundStyle(BugChaserPalette.forecast.opacity(0.55))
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
            }
            .chartYScale(domain: 0...yMax)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                    AxisGridLine(stroke: StrokeStyle(dash: [2, 4])).foregroundStyle(BugChaserPalette.border)
                    AxisValueLabel()
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    if let label = value.as(String.self) {
                        AxisValueLabel {
                            Text(label)
                                .font(.system(size: 9))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .chartXSelection(value: $selectedLabel)
            .chartGesture { proxy in
                DragGesture(minimumDistance: 0)
                    .onChanged { proxy.selectXValue(at: $0.location.x) }
            }
            .frame(height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Valley fever actual YTD monthly pace and 6-month seasonal case forecast")
            .accessibilityValue({
                guard let selected else { return "" }
                switch selected {
                case .actual(let bar):
                    return "Actual \(bar.label), \(Int(bar.monthlyAverage.rounded())) cases per month"
                case .predicted(let point):
                    return "Predicted \(point.monthLabel), \(Int(point.predictedCases.rounded())) cases"
                }
            }())

            Label("Solid bars show actual YTD averages. Dashed curve projects monthly seasonal cases.", systemImage: "hand.draw")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)

            ForecastDisclaimer(methodology: forecast.methodology)
                .padding(.top, 2)
        }
        .padding(18).modifier(BugChaserPanel())
    }
}
