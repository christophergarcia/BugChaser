import Charts
import SwiftData
import SwiftUI

struct ValleyFeverRow: View {
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var reports: [ValleyFeverReport]

    var body: some View {
        let forecast = DiseaseForecaster.forecastValleyFever(reports)
        ReportRow {
            if let current = reports.first {
                ReportSummary(title: "Valley fever", result: current.cases.map { "\($0.formatted()) cases" } ?? "Unavailable")
                Text("Preliminary year to date · \(SampleDay.label(current.cutoff))")
                if let prior = current.priorYear(in: reports), let count = prior.cases {
                    let year = String(SampleDay.calendar.component(.year, from: prior.cutoff))
                    Text("\(count) in the same period in \(year)").font(.footnote)
                }
                if let forecast {
                    Text("About \(forecast.projectedSixMonthTotal.formatted()) cases forecast over 6 months")
                        .font(.footnote).foregroundStyle(BugChaserPalette.forecast)
                }
            } else {
                Text("Valley fever").reportName()
                Text("No saved Kern County case reports")
            }
        }
    }
}

struct ValleyFeverDetailView: View {
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var reports: [ValleyFeverReport]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ReportTitle("Valley fever")
                if let current = reports.first {
                    VStack(alignment: .leading, spacing: 5) {
                        ReadingDate(label: "Year to date through", date: current.cutoff)
                        ReportValue(value: current.cases.map { "\($0.formatted()) cases" } ?? "Count unavailable")
                        Text("Preliminary count for Kern County").font(.subheadline)
                            .foregroundStyle(BugChaserPalette.muted)
                        if let prior = current.priorYear(in: reports),
                           let change = current.change(from: prior) {
                            let percent = abs(change).formatted(.percent.precision(.fractionLength(0...1)))
                            let year = String(SampleDay.calendar.component(.year, from: prior.cutoff))
                            Text(change == 0 ? "Same count as this period in \(year)." :
                                    "\(percent) \(change > 0 ? "higher" : "lower") than the same period in \(year).")
                                .font(.subheadline.weight(.medium))
                        }
                    }

                    if let comparison = YearComparison(current: current, reports: reports) {
                        let observations = reports.reversed().compactMap { report in
                            report.cases.map { DailyPoint(date: report.cutoff, value: Double($0)) }
                        }
                        HistoryReport(title: "Valley fever", region: "Kern County",
                                      source: "CDPH · Preliminary Valley fever reports", comparison: comparison,
                                      points: observations)
                    }
                    if let forecast = DiseaseForecaster.forecastValleyFever(reports) {
                        Divider()
                        ValleyForecastChart(forecast: forecast)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Year-to-date totals").font(.headline)
                        ForEach(reports) { report in
                            LabeledContent("Through \(SampleDay.label(report.cutoff))",
                                           value: report.cases?.formatted() ?? "Unavailable")
                        }
                    }
                    .font(.subheadline)
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("About these reports").font(.headline)
                    Text("CDPH updates these cumulative counts monthly. They include confirmed, probable, and suspect cases of Valley fever among Kern County residents. Counts may change as reports are reviewed.")
                    Link("CDPH preliminary Valley fever data", destination: ValleyFeverClient.source)
                        .foregroundStyle(BugChaserPalette.greenAccent)
                }
                .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 21).padding(.top, 8).padding(.bottom, 30).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Reported cases").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ValleyForecastChart: View {
    let forecast: ValleyFeverForecast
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

        var tick: String {
            switch self {
            case .actual(let bar): String(bar.year)
            case .predicted(let point): point.date.formatted(Date.FormatStyle(timeZone: .gmt).month(.abbreviated))
            }
        }
    }

    var body: some View {
        let items: [SelectionItem] = forecast.observedBars.map(SelectionItem.actual)
            + forecast.points.map(SelectionItem.predicted)
        let selected: SelectionItem? = selectedLabel.flatMap { lbl in
            items.first { $0.label == lbl }
        } ?? forecast.observedBars.last.map(SelectionItem.actual)

        let maxActual = forecast.observedBars.map(\.monthlyAverage).max() ?? 0
        let maxPredicted = forecast.points.map(\.upperCases).max() ?? 0
        let yMax = max(max(maxActual, maxPredicted) * 1.12, 10)

        VStack(alignment: .leading, spacing: 12) {
            if let selected {
                VStack(alignment: .leading, spacing: 4) {
                    switch selected {
                    case .actual(let bar):
                        Text("Monthly average · \(bar.label)").font(.subheadline.weight(.medium))
                        Text("\(Int(bar.monthlyAverage.rounded()).formatted()) cases per month")
                            .font(.title2.bold().monospacedDigit())
                        Text("\(bar.ytdCases.formatted()) cases in \(bar.elapsedMonths) months")
                            .font(.footnote.monospacedDigit()).foregroundStyle(BugChaserPalette.muted)
                    case .predicted(let point):
                        Text("Forecast · \(point.monthLabel)").font(.subheadline.weight(.medium))
                        Text("≈\(Int(point.predictedCases.rounded()).formatted()) cases")
                            .font(.title2.bold().monospacedDigit()).foregroundStyle(BugChaserPalette.forecast)
                        Text("80% range \(Int(point.lowerCases.rounded()).formatted())–\(Int(point.upperCases.rounded()).formatted())")
                            .font(.footnote.monospacedDigit()).foregroundStyle(BugChaserPalette.muted)
                    }
                }
            }
            Chart {
                ForEach(forecast.observedBars) { bar in
                    BarMark(x: .value("Period", bar.label),
                            y: .value("Cases per month", bar.monthlyAverage))
                        .foregroundStyle(BugChaserPalette.blueAccent.opacity(selected?.label == bar.label ? 1.0 : 0.78))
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
                        .foregroundStyle(BugChaserPalette.canvas)
                        .symbolSize(selected?.label == point.monthLabel ? 24 : 14)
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
                    if let label = value.as(String.self), let item = items.first(where: { $0.label == label }) {
                        AxisValueLabel(collisionResolution: .greedy) {
                            Text(item.tick).font(.caption2).lineLimit(1)
                        }
                    }
                }
            }
            .historySelection($selectedLabel)
            .frame(height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("valley.chart")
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
            .accessibilityAdjustableAction { direction in
                guard let selected, let index = items.firstIndex(of: selected) else { return }
                switch direction {
                case .increment: selectedLabel = items[min(index + 1, items.count - 1)].label
                case .decrement: selectedLabel = items[max(0, index - 1)].label
                @unknown default: break
                }
            }

            ForecastLegend(actualColor: BugChaserPalette.blueAccent, actualLabel: "YTD average")
            Text("Drag to compare monthly averages with the next six months of projected cases.")
                .font(.footnote).foregroundStyle(BugChaserPalette.muted)
            Text("About \(forecast.projectedSixMonthTotal.formatted()) cases are projected over six months, with an 80% range of \(forecast.projectedSixMonthLower.formatted())–\(forecast.projectedSixMonthUpper.formatted()).")
                .font(.subheadline)
            Divider().padding(.vertical, 8)
            ForecastDisclaimer(methodology: forecast.methodology)
        }
    }
}
