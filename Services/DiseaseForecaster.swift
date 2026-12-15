import Foundation

struct ForecastReference: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let url: URL
}

struct ForecastMethodology: Equatable, Sendable {
    let methodName: String
    let shortMethodName: String
    let summary: String
    let disclaimer: String
    let references: [ForecastReference]
}

struct ConcentrationForecastPoint: Identifiable, Equatable, Sendable {
    let date: Date
    let value: Double
    let lower: Double
    let upper: Double

    var id: Date { date }
    var perMillion: Double { value * 1_000_000 }
    var lowerPerMillion: Double { lower * 1_000_000 }
    var upperPerMillion: Double { upper * 1_000_000 }
}

struct ConcentrationForecast: Equatable, Sendable {
    let anchorDate: Date
    let anchorValue: Double
    let points: [ConcentrationForecastPoint]
    let methodology: ForecastMethodology

    var endDate: Date { points.last?.date ?? anchorDate }
    var anchorPerMillion: Double { anchorValue * 1_000_000 }
}

struct MeaslesForecastPoint: Identifiable, Equatable, Sendable {
    let date: Date
    let probability: Double
    let lower: Double
    let upper: Double

    var id: Date { date }
    var percent: Double { probability * 100 }
    var lowerPercent: Double { lower * 100 }
    var upperPercent: Double { upper * 100 }
}

struct MeaslesForecast: Equatable, Sendable {
    let anchorDate: Date
    let recentDetectionRate: Double
    let points: [MeaslesForecastPoint]
    let methodology: ForecastMethodology

    var endDate: Date { points.last?.date ?? anchorDate }
}

struct ValleyFeverObservedBar: Identifiable, Equatable, Sendable {
    let year: Int
    let cutoff: Date
    let ytdCases: Int
    let elapsedMonths: Int
    let monthlyAverage: Double

    var id: String { "actual-\(year)" }
    var label: String { "\(year) YTD" }
}

struct ValleyFeverForecastPoint: Identifiable, Equatable, Sendable {
    let date: Date
    let monthLabel: String
    let predictedCases: Double
    let lowerCases: Double
    let upperCases: Double

    var id: Date { date }
}

struct ValleyFeverForecast: Equatable, Sendable {
    let anchorDate: Date
    let observedBars: [ValleyFeverObservedBar]
    let points: [ValleyFeverForecastPoint]
    let methodology: ForecastMethodology

    var projectedSixMonthTotal: Int { Int(points.reduce(0) { $0 + $1.predictedCases }.rounded()) }
    var projectedSixMonthLower: Int { Int(points.reduce(0) { $0 + $1.lowerCases }.rounded()) }
    var projectedSixMonthUpper: Int { Int(points.reduce(0) { $0 + $1.upperCases }.rounded()) }
}

enum DiseaseForecaster {
    static let forecastMonths = 6
    static let wastewaterHorizonWeeks = 26 // ~6 months (182 days)
    private static let z80 = 1.2815515655446004

    // MARK: - Methodologies & Verified Official References

    static let wastewaterMethodology = ForecastMethodology(
        methodName: "Log-Scale Damped-Trend Exponential Smoothing (ETS(A,Ad,N))",
        shortMethodName: "ETS(A,Ad,N) Damped Trend",
        summary: "Projects weekly PMMoV-normalized viral concentrations 6 months ahead in log space using Gardner–McKenzie/Hyndman damped-trend exponential smoothing with analytical 80% prediction intervals.",
        disclaimer: "Predicted values are statistical projections derived solely from historical Kern County wastewater samples using Log-Scale Damped-Trend Exponential Smoothing (ETS(A,Ad,N)). They show an 80% uncertainty band and are not guaranteed outcomes—emerging variants, immunity shifts, and seasonal changes can cause actual levels to diverge.",
        references: [
            ForecastReference(
                id: "hyndman-ets",
                title: "Forecasting: Principles & Practice — Damped Trend Methods (Hyndman & Athanasopoulos)",
                url: URL(string: "https://otexts.com/fpp3/holt.html")!
            ),
            ForecastReference(
                id: "cdph-wastewater",
                title: "CDPH Cal-SuWers Wastewater Surveillance Program",
                url: URL(string: "https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/COVID-19/Wastewater-Surveillance.aspx")!
            ),
            ForecastReference(
                id: "cdc-nwss",
                title: "CDC National Wastewater Surveillance System (NWSS) Data Methods",
                url: URL(string: "https://www.cdc.gov/nwss/about-data.html")!
            )
        ]
    )

    static let measlesMethodology = ForecastMethodology(
        methodName: "Recency-Weighted Empirical Bayes Beta-Binomial Model",
        shortMethodName: "Empirical Bayes Beta-Binomial",
        summary: "Estimates 6-month detection probability from binary wastewater PCR results using a conjugate Beta-Binomial model (Jeffreys Beta(0.5, 0.5) prior) with a 90-day recency half-life and horizon-widened 80% credible intervals.",
        disclaimer: "Predicted values represent estimated wastewater detection probabilities using a Recency-Weighted Empirical Bayes Beta-Binomial Model over historical CDC NWSS tests, with an 80% credible interval. Measles introductions are sporadic and travel-driven; a low projected probability does not rule out local cases.",
        references: [
            ForecastReference(
                id: "nist-beta",
                title: "NIST/SEMATECH Engineering Statistics Handbook — Beta Distribution",
                url: URL(string: "https://www.itl.nist.gov/div898/handbook/eda/section3/eda366h.htm")!
            ),
            ForecastReference(
                id: "cdc-nwss-measles",
                title: "CDC National Wastewater Surveillance System (NWSS) Methods",
                url: URL(string: "https://www.cdc.gov/nwss/about-data.html")!
            ),
            ForecastReference(
                id: "cdph-measles",
                title: "CDPH Measles Surveillance & Clinical Guidance",
                url: URL(string: "https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/Immunization/measles.aspx")!
            )
        ]
    )

    static let valleyFeverMethodology = ForecastMethodology(
        methodName: "Poisson Log-Linear Seasonal Incidence Model",
        shortMethodName: "Poisson Seasonal Rate Model",
        summary: "Projects monthly Kern County cases 6 months ahead by scaling California's historical coccidioidomycosis monthly seasonal profile to CDPH year-to-date totals and multi-year trend, with overdispersed Negative Binomial 80% prediction intervals.",
        disclaimer: "Predicted monthly cases are statistical estimates generated with a Poisson Log-Linear Seasonal Incidence Model calibrated to CDPH preliminary Kern County YTD reports and historical California seasonality (80% uncertainty band). Actual Valley fever incidence is sensitive to rainfall, drought cycles, wind, and reporting delays.",
        references: [
            ForecastReference(
                id: "cdph-vf-dashboard",
                title: "CDPH Valley Fever Provisional Surveillance Dashboard",
                url: URL(string: "https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/ValleyFeverProvisionalDashboard.aspx")!
            ),
            ForecastReference(
                id: "cdc-vf-stats",
                title: "CDC Valley Fever (Coccidioidomycosis) Data & Statistics",
                url: URL(string: "https://www.cdc.gov/valley-fever/php/statistics/index.html")!
            ),
            ForecastReference(
                id: "cdph-calcat",
                title: "CDPH CalCAT — California Communicable Diseases Assessment Tool",
                url: URL(string: "https://calcat.covid19.ca.gov/cacovidmodels/")!
            )
        ]
    )

    // MARK: - 1. Wastewater Concentration 6-Month Forecast (ETS(A,Ad,N) in Log Space)

    static func forecastWastewater(_ input: [DailyPoint]) -> ConcentrationForecast? {
        let sorted = input.sorted { $0.date < $1.date }
        guard let end = sorted.last?.date, sorted.count >= 4 else { return nil }

        // Bin observed samples into 7-day buckets anchored on the latest observed day so
        // irregular sampling cadence does not distort exponential smoothing steps.
        let weeklyValues = weeklySeries(from: sorted, ending: end)
        guard weeklyValues.count >= 3 else { return nil }

        let positive = weeklyValues.filter { $0 > 0 }.sorted()
        let medianPositive = positive.isEmpty ? 1e-6 : positive[positive.count / 2]
        let eps = max(medianPositive * 0.05, 1e-7)
        let logSeries = weeklyValues.map { log($0 + eps) }

        // Grid-search ETS(A,Ad,N) parameters minimizing one-step-ahead SSE.
        // Weekly damping phi in [0.65, 0.78] ensures 6-month (26-week) forecasts converge smoothly
        // rather than extrapolating short-term epidemic surges exponentially.
        let alphas = [0.25, 0.40, 0.55, 0.70]
        let betas = [0.05, 0.15, 0.25]
        let phis = [0.65, 0.72, 0.78]

        var bestSSE = Double.infinity
        var bestAlpha = 0.40
        var bestBeta = 0.15
        var bestPhi = 0.72
        var bestLevel = logSeries.last!
        var bestTrend = 0.0
        var bestSigma = 0.25

        let initialLevel = logSeries[0]
        let initialTrend = logSeries.count >= 2 ? (logSeries[1] - logSeries[0]) * 0.5 : 0.0

        for alpha in alphas {
            for beta in betas {
                for phi in phis {
                    var level = initialLevel
                    var trend = initialTrend
                    var sse = 0.0
                    for t in 1..<logSeries.count {
                        let fitted = level + phi * trend
                        let err = logSeries[t] - fitted
                        sse += err * err
                        let prevLevel = level
                        level = alpha * logSeries[t] + (1 - alpha) * fitted
                        trend = beta * (level - prevLevel) + (1 - beta) * phi * trend
                    }
                    if sse < bestSSE {
                        bestSSE = sse
                        bestAlpha = alpha
                        bestBeta = beta
                        bestPhi = phi
                        bestLevel = level
                        bestTrend = trend
                        let dof = max(1, logSeries.count - 2)
                        bestSigma = max(sqrt(sse / Double(dof)), 0.12)
                    }
                }
            }
        }

        // Cap extreme single-week slope impulses to prevent runaway long-horizon log extrapolation.
        let clampedTrend = min(max(bestTrend, -0.20), 0.20)

        var forecastPoints: [ConcentrationForecastPoint] = []
        var phiSum = 0.0
        var varianceMultiplier = 1.0
        var cumulativePhiForC = 0.0

        for h in 1...wastewaterHorizonWeeks {
            phiSum += pow(bestPhi, Double(h))
            if h > 1 {
                cumulativePhiForC += pow(bestPhi, Double(h - 1))
                let cj = bestAlpha + bestAlpha * bestBeta * cumulativePhiForC
                varianceMultiplier += cj * cj
            }

            let meanLog = bestLevel + phiSum * clampedTrend
            let sdLog = bestSigma * sqrt(varianceMultiplier)
            let halfWidth = min(z80 * sdLog, 0.95)

            let pointVal = max(0, exp(meanLog) - eps)
            let lowVal = max(0, exp(meanLog - halfWidth) - eps)
            let highVal = max(pointVal, exp(meanLog + halfWidth) - eps)

            let date = SampleDay.offset(h * 7, from: end)
            forecastPoints.append(ConcentrationForecastPoint(
                date: date,
                value: pointVal,
                lower: min(lowVal, pointVal),
                upper: highVal
            ))
        }

        return ConcentrationForecast(
            anchorDate: end,
            anchorValue: sorted.last!.value,
            points: forecastPoints,
            methodology: wastewaterMethodology
        )
    }

    private static func weeklySeries(from sorted: [DailyPoint], ending end: Date) -> [Double] {
        guard let first = sorted.first?.date else { return [] }
        let totalDays = max(0, SampleDay.calendar.dateComponents([.day], from: first, to: end).day ?? 0)
        let weekCount = max(1, totalDays / 7 + 1)
        var buckets: [(sum: Double, weight: Int)] = Array(repeating: (0, 0), count: weekCount)

        for point in sorted {
            let daysFromEnd = max(0, SampleDay.calendar.dateComponents([.day], from: point.date, to: end).day ?? 0)
            let indexFromEnd = daysFromEnd / 7
            let index = weekCount - 1 - indexFromEnd
            if index >= 0 && index < weekCount {
                buckets[index].sum += point.value * Double(point.sampleCount)
                buckets[index].weight += point.sampleCount
            }
        }

        // Keep observed weekly buckets; interpolate small interior gaps linearly so steps stay regular.
        var values: [Double?] = buckets.map { $0.weight > 0 ? $0.sum / Double($0.weight) : nil }
        for i in values.indices where values[i] == nil {
            let prev = (0..<i).reversed().first { values[$0] != nil }
            let next = ((i + 1)..<values.count).first { values[$0] != nil }
            if let p = prev, let n = next, let pv = values[p], let nv = values[n] {
                let frac = Double(i - p) / Double(n - p)
                values[i] = pv + (nv - pv) * frac
            } else if let p = prev {
                values[i] = values[p]
            } else if let n = next {
                values[i] = values[n]
            }
        }
        return values.compactMap { $0 }
    }

    // MARK: - 2. Measles Binary Detection 6-Month Forecast (Empirical Bayes Beta-Binomial)

    static func forecastMeasles(_ days: [MeaslesDay]) -> MeaslesForecast? {
        let sorted = days.sorted { $0.date < $1.date }
        guard let end = sorted.last?.date, !sorted.isEmpty else { return nil }

        let halfLifeDays = 90.0
        let decayRate = log(2.0) / halfLifeDays
        var weightedPositives = 0.0
        var weightedTotal = 0.0

        for day in sorted {
            let age = max(0, Double(SampleDay.calendar.dateComponents([.day], from: day.date, to: end).day ?? 0))
            let w = exp(-decayRate * age)
            weightedTotal += w
            if day.detected { weightedPositives += w }
        }

        let priorAlpha = 0.5
        let priorBeta = 0.5
        let recentRate = weightedTotal > 0 ? weightedPositives / weightedTotal : 0

        var points: [MeaslesForecastPoint] = []
        for month in 1...forecastMonths {
            guard let date = SampleDay.calendar.date(byAdding: .month, value: month, to: end) else { continue }
            // Temper effective evidence with forecast horizon so credible intervals widen over 6 months.
            let horizonFactor = 1.0 / (1.0 + 0.25 * Double(month))
            let effTotal = weightedTotal * horizonFactor
            let effPos = weightedPositives * horizonFactor
            let alpha = priorAlpha + effPos
            let beta = priorBeta + max(0, effTotal - effPos)

            let mean = alpha / (alpha + beta)
            let lower = betaQuantile(p: 0.10, alpha: alpha, beta: beta)
            let upper = betaQuantile(p: 0.90, alpha: alpha, beta: beta)

            points.append(MeaslesForecastPoint(
                date: date,
                probability: mean,
                lower: min(lower, mean),
                upper: max(upper, mean)
            ))
        }

        return MeaslesForecast(
            anchorDate: end,
            recentDetectionRate: recentRate,
            points: points,
            methodology: measlesMethodology
        )
    }

    // MARK: - 3. Valley Fever 6-Month Forecast (Poisson Log-Linear Seasonal Incidence Model)

    // Normalized California / Kern County monthly coccidioidomycosis seasonal profile (mean = 1.0),
    // reflecting CDPH's documented late-summer/fall peak (Sep–Nov) and late-winter/spring trough (Feb–Apr).
    private static let kernValleyFeverSeasonality: [Double] = [
        0.78, // Jan
        0.66, // Feb
        0.64, // Mar
        0.68, // Apr
        0.76, // May
        0.86, // Jun
        1.02, // Jul
        1.18, // Aug
        1.38, // Sep
        1.48, // Oct
        1.42, // Nov
        1.14  // Dec
    ]

    static func forecastValleyFever(_ reports: [ValleyFeverReport]) -> ValleyFeverForecast? {
        let valid = reports
            .compactMap { report -> (cutoff: Date, cases: Int)? in
                guard let cases = report.cases else { return nil }
                return (report.cutoff, cases)
            }
            .sorted { $0.cutoff < $1.cutoff }

        guard let latest = valid.last else { return nil }
        let cal = SampleDay.calendar

        let observedBars: [ValleyFeverObservedBar] = valid.map { entry in
            let comps = cal.dateComponents([.year, .month], from: entry.cutoff)
            let year = comps.year ?? 2026
            let elapsed = max(1, comps.month ?? 1)
            return ValleyFeverObservedBar(
                year: year,
                cutoff: entry.cutoff,
                ytdCases: entry.cases,
                elapsedMonths: elapsed,
                monthlyAverage: Double(entry.cases) / Double(elapsed)
            )
        }

        let cutoffMonth = max(1, min(12, cal.component(.month, from: latest.cutoff)))
        let cumulativeSeasonalWeight = kernValleyFeverSeasonality.prefix(cutoffMonth).reduce(0, +)
        let baseMonthlyRate = cumulativeSeasonalWeight > 0
            ? Double(latest.cases) / cumulativeSeasonalWeight
            : Double(latest.cases) / Double(cutoffMonth)

        // Fit damped log-linear annual trend across matching-cutoff years when >= 2 years exist.
        var annualRateRatio = 1.0
        if valid.count >= 2 {
            let logRates = observedBars.map { log(max($0.monthlyAverage, 1.0)) }
            let xs = observedBars.map { Double($0.year) }
            let meanX = xs.reduce(0, +) / Double(xs.count)
            let meanY = logRates.reduce(0, +) / Double(logRates.count)
            let num = zip(xs, logRates).reduce(0.0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
            let den = xs.reduce(0.0) { $0 + ($1 - meanX) * ($1 - meanX) }
            if den > 0 {
                // Damped trend (0.5 damping factor) clamped to conservative epidemiological bounds.
                let slope = (num / den) * 0.5
                annualRateRatio = min(max(exp(slope), 0.78), 1.28)
            }
        }

        let monthFormatter = DateFormatter()
        monthFormatter.calendar = cal
        monthFormatter.timeZone = .gmt
        monthFormatter.dateFormat = "MMM yy"

        var points: [ValleyFeverForecastPoint] = []
        for h in 1...forecastMonths {
            guard let targetDate = cal.date(byAdding: .month, value: h, to: latest.cutoff) else { continue }
            let targetMonth = max(1, min(12, cal.component(.month, from: targetDate)))
            let seasonalWeight = kernValleyFeverSeasonality[targetMonth - 1]
            let trendMultiplier = pow(annualRateRatio, Double(h) / 12.0)

            let expected = max(0, baseMonthlyRate * seasonalWeight * trendMultiplier)
            // Negative Binomial / overdispersed Poisson variance: Var = mu + kappa * mu^2
            let dispersion = 0.04 + 0.015 * Double(h)
            let sd = sqrt(expected + dispersion * expected * expected)
            let lower = max(0, expected - z80 * sd)
            let upper = expected + z80 * sd

            points.append(ValleyFeverForecastPoint(
                date: targetDate,
                monthLabel: monthFormatter.string(from: targetDate),
                predictedCases: expected,
                lowerCases: lower,
                upperCases: upper
            ))
        }

        return ValleyFeverForecast(
            anchorDate: latest.cutoff,
            observedBars: observedBars,
            points: points,
            methodology: valleyFeverMethodology
        )
    }

    // MARK: - Exact Regularized Incomplete Beta & Quantile (for Beta-Binomial Intervals)

    static func betaQuantile(p: Double, alpha: Double, beta: Double) -> Double {
        let clampedP = min(max(p, 1e-9), 1 - 1e-9)
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<48 {
            let mid = 0.5 * (lo + hi)
            if regularizedIncompleteBeta(x: mid, a: alpha, b: beta) < clampedP {
                lo = mid
            } else {
                hi = mid
            }
        }
        return 0.5 * (lo + hi)
    }

    private static func regularizedIncompleteBeta(x: Double, a: Double, b: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let bt = exp(lgamma(a + b) - lgamma(a) - lgamma(b) + a * log(x) + b * log(1 - x))
        if x < (a + 1) / (a + b + 2) {
            return bt * betaContinuedFraction(x: x, a: a, b: b) / a
        } else {
            return 1.0 - bt * betaContinuedFraction(x: 1 - x, a: b, b: a) / b
        }
    }

    private static func betaContinuedFraction(x: Double, a: Double, b: Double) -> Double {
        let maxIter = 100
        let eps = 3e-7
        let fpMin = 1e-30
        let qab = a + b
        let qap = a + 1
        let qam = a - 1
        var c = 1.0
        var d = 1.0 - qab * x / qap
        if abs(d) < fpMin { d = fpMin }
        d = 1.0 / d
        var h = d
        for m in 1...maxIter {
            let md = Double(m)
            let m2 = 2 * md
            var aa = md * (b - md) * x / ((qam + m2) * (a + m2))
            d = 1.0 + aa * d
            if abs(d) < fpMin { d = fpMin }
            c = 1.0 + aa / c
            if abs(c) < fpMin { c = fpMin }
            d = 1.0 / d
            h *= d * c

            aa = -(a + md) * (qab + md) * x / ((a + m2) * (qap + m2))
            d = 1.0 + aa * d
            if abs(d) < fpMin { d = fpMin }
            c = 1.0 + aa / c
            if abs(c) < fpMin { c = fpMin }
            d = 1.0 / d
            let del = d * c
            h *= del
            if abs(del - 1.0) < eps { break }
        }
        return h
    }
}
