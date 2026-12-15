import Charts
import SwiftUI

enum BugChaserPalette {
    // Kern County Brand Standards Guide, p. 5. Keep the banner colors fixed in both appearances.
    private static let navy: UInt32 = 0x093547
    private static let lightGreen: UInt32 = 0xACC657
    static let countyBlue = Color(uiColor: rgb(navy))
    static let countyGreen = Color(uiColor: rgb(0x80A43F))
    static let radar = Color(uiColor: rgb(lightGreen))

    // Use the darker county green for small text on light surfaces.
    static let greenAccent = adaptive(0x375C2D, lightGreen)
    static let blueAccent = adaptive(navy, 0xA3D3E7)
    static let canvas = adaptive(0xF1F6F8, 0x061922)
    static let surface = adaptive(0xFFFFFF, 0x102C39)
    static let ink = adaptive(navy, 0xF0F7FA)
    static let muted = adaptive(0x506976, 0xB0C7D1)
    static let border = adaptive(0xD7E4E9, 0x2B4957)
    static let forecast = adaptive(0x94590D, 0xF2BF6D)
    static let forecastRegion = adaptive(0xB37820, 0xF2BF6D)

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in rgb(traits.userInterfaceStyle == .dark ? dark : light) })
    }
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(.caption2, design: .monospaced).weight(.semibold))
            .tracking(1.1)
    }
}

struct BugChaserPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(BugChaserPalette.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(BugChaserPalette.border, lineWidth: 1) }
    }
}

struct ReportIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(BugChaserPalette.greenAccent)
            .frame(width: 32, height: 32)
            .background(BugChaserPalette.countyGreen.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

struct ActivityBadge: View {
    let level: ActivityLevel?
    let example: Bool
    var body: some View {
        let color = level?.color ?? BugChaserPalette.muted
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text((example ? "Example · " : "") + (level?.title ?? "Limited history"))
                .font(.caption.weight(.semibold))
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(color)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }
}

struct SignalPlot: ChartContent {
    let points: [DailyPoint]
    let color: Color

    var body: some ChartContent {
        ForEach(points) { point in
            AreaMark(x: .value("Sample date", point.date),
                     y: .value("Copies per million PMMoV", point.perMillion),
                     series: .value("Series", "ActualArea"))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.24), color.opacity(0.015)],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Sample date", point.date),
                     y: .value("Copies per million PMMoV", point.perMillion),
                     series: .value("Series", "Actual"))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        if points.count == 1, let point = points.first {
            PointMark(x: .value("Sample date", point.date), y: .value("Copies per million PMMoV", point.perMillion))
                .foregroundStyle(color)
        }
    }
}

struct ForecastSignalPlot: ChartContent {
    let forecast: ConcentrationForecast
    var showRegionAndBoundary: Bool = true
    var showConfidenceBand: Bool = true

    private var curvePoints: [(date: Date, value: Double)] {
        [(forecast.anchorDate, forecast.anchorPerMillion)]
            + forecast.points.map { ($0.date, $0.perMillion) }
    }

    var body: some ChartContent {
        if showRegionAndBoundary {
            RectangleMark(xStart: .value("Forecast start", forecast.anchorDate),
                          xEnd: .value("Forecast end", forecast.endDate))
                .foregroundStyle(BugChaserPalette.forecastRegion.opacity(0.075))
        }
        if showConfidenceBand {
            AreaMark(x: .value("Forecast date", forecast.anchorDate),
                     yStart: .value("Lower bound", forecast.anchorPerMillion),
                     yEnd: .value("Upper bound", forecast.anchorPerMillion),
                     series: .value("Series", "ForecastBand"))
                .foregroundStyle(BugChaserPalette.forecast.opacity(0.18))
            ForEach(forecast.points) { point in
                AreaMark(x: .value("Forecast date", point.date),
                         yStart: .value("Lower bound", point.lowerPerMillion),
                         yEnd: .value("Upper bound", point.upperPerMillion),
                         series: .value("Series", "ForecastBand"))
                    .foregroundStyle(BugChaserPalette.forecast.opacity(0.18))
            }
        }
        ForEach(curvePoints, id: \.date) { pt in
            LineMark(x: .value("Forecast date", pt.date),
                     y: .value("Predicted concentration", pt.value),
                     series: .value("Series", "Predicted"))
                .foregroundStyle(BugChaserPalette.forecast)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 4]))
        }
        if showRegionAndBoundary {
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
    }
}

struct ForecastLegend: View {
    let actualColor: Color
    var actualLabel: String = "Actual"
    var predictedLabel: String = "6M predicted (80% range)"

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Capsule()
                    .fill(actualColor)
                    .frame(width: 16, height: 3)
                Text(actualLabel)
            }
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    Capsule().fill(BugChaserPalette.forecast).frame(width: 6, height: 2.5)
                    Capsule().fill(BugChaserPalette.forecast).frame(width: 6, height: 2.5)
                }
                .padding(.vertical, 3).padding(.horizontal, 3)
                .background(BugChaserPalette.forecast.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                Text(predictedLabel)
            }
            Spacer(minLength: 0)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(BugChaserPalette.muted)
        // The forecast boundary label sits above the chart's plot area.
        .padding(.bottom, 16)
    }
}

struct ForecastDisclaimer: View {
    let methodology: ForecastMethodology

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BugChaserPalette.forecast)
                Eyebrow(text: "6-Month Forecast Disclaimer")
                    .foregroundStyle(BugChaserPalette.forecast)
            }
            Text("Method: \(methodology.methodName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BugChaserPalette.ink)
            Text(methodology.disclaimer)
                .font(.caption)
                .foregroundStyle(BugChaserPalette.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(methodology.references) { ref in
                    Link(destination: ref.url) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.caption2)
                            Text(ref.title)
                                .font(.caption.weight(.medium))
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .foregroundStyle(BugChaserPalette.greenAccent)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(BugChaserPalette.forecastRegion.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(BugChaserPalette.forecast.opacity(0.28), lineWidth: 1)
        }
    }
}

// U.S. Census Bureau TIGERweb, Kern County (GEOID 06029), State_County layer 1.
// https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/State_County/MapServer/1
// North-up Web Mercator, simplified for the banner in a 1000 × 480 coordinate space.
private struct KernCountyBoundary: Shape {
    static let heightToWidth: CGFloat = 480.0 / 1000
    private static let outline = Path { path in
        path.addLines([
            .init(x: 0, y: 4), .init(x: 670, y: 3), .init(x: 828, y: 3),
            .init(x: 875, y: 6), .init(x: 881, y: 6), .init(x: 881, y: 0),
            .init(x: 993, y: 0), .init(x: 993, y: 42), .init(x: 986, y: 42),
            .init(x: 986, y: 56), .init(x: 1000, y: 56), .init(x: 1000, y: 70),
            .init(x: 993, y: 70), .init(x: 994, y: 464), .init(x: 520, y: 466),
            .init(x: 520, y: 473), .init(x: 513, y: 473), .init(x: 509, y: 470),
            .init(x: 509, y: 466), .init(x: 504, y: 466), .init(x: 510, y: 480),
            .init(x: 472, y: 479), .init(x: 472, y: 469), .init(x: 369, y: 468),
            .init(x: 369, y: 447), .init(x: 356, y: 447), .init(x: 356, y: 440),
            .init(x: 315, y: 440), .init(x: 314, y: 427), .init(x: 280, y: 427),
            .init(x: 280, y: 344), .init(x: 273, y: 344), .init(x: 273, y: 337),
            .init(x: 245, y: 338), .init(x: 248, y: 295), .init(x: 204, y: 297),
            .init(x: 205, y: 255), .init(x: 149, y: 255), .init(x: 149, y: 213),
            .init(x: 122, y: 213), .init(x: 122, y: 171), .init(x: 78, y: 171),
            .init(x: 76, y: 157), .init(x: 70, y: 157), .init(x: 70, y: 150),
            .init(x: 63, y: 150), .init(x: 63, y: 143), .init(x: 56, y: 143),
            .init(x: 56, y: 136), .init(x: 49, y: 136), .init(x: 49, y: 130),
            .init(x: 42, y: 130), .init(x: 42, y: 88), .init(x: 0, y: 88)
        ])
        path.closeSubpath()
    }

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 1000, rect.height / 480)
        let transform = CGAffineTransform(translationX: rect.midX - 500 * scale, y: rect.midY - 240 * scale)
            .scaledBy(x: scale, y: scale)
        return Self.outline.applying(transform)
    }
}

struct RadarArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let countyWidth = min(size.width - 4, size.height * 1.95)
            let center = CGPoint(x: size.width - 2 - countyWidth / 2, y: size.height / 2)
            let radius = countyWidth * 0.57
            let county = KernCountyBoundary()
            ZStack(alignment: .topLeading) {
                grid(center: CGPoint(x: radius, y: radius), radius: radius)
                    .frame(width: radius * 2, height: radius * 2)
                    .mask(RadialGradient(colors: [.white, .clear], center: .center,
                                         startRadius: radius * 0.65, endRadius: radius))
                    .position(center)
                Group {
                    if reduceMotion {
                        sweep(radius: radius, turn: 0.62)
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: scenePhase != .active)) { frame in
                            let period = 5.0
                            let elapsed = frame.date.timeIntervalSinceReferenceDate
                            sweep(radius: radius, turn: elapsed.truncatingRemainder(dividingBy: period) / period)
                        }
                    }
                }
                .frame(width: 2 * radius, height: 2 * radius)
                .frame(width: countyWidth, height: countyWidth * KernCountyBoundary.heightToWidth)
                .clipShape(county)
                .background { county.fill(BugChaserPalette.countyGreen.opacity(0.16)) }
                .overlay {
                    county.stroke(BugChaserPalette.radar.opacity(0.9),
                                  style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
                }
                .scaleEffect(0.75)
                .position(center)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func sweep(radius: CGFloat, turn: Double) -> some View {
        Rectangle()
            .fill(BugChaserPalette.radar)
            .colorEffect(ShaderLibrary.radarSweep(.float(radius), .float(turn), .float(reduceMotion ? 0.7 : 0.16)))
    }

    private func grid(center: CGPoint, radius: CGFloat) -> some View {
        Canvas { ctx, size in
            let green = BugChaserPalette.countyGreen
            for x in stride(from: CGFloat(0), through: size.width, by: 18) {
                for y in stride(from: CGFloat(4), through: size.height, by: 18) {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.3, height: 1.3)),
                             with: .color(green.opacity(0.24)))
                }
            }
            for i in 1...5 {
                let r = radius * CGFloat(i) / 5
                let circle = Path(ellipseIn: CGRect(x: center.x-r, y: center.y-r, width: 2*r, height: 2*r))
                ctx.stroke(circle, with: .color(green.opacity(i == 4 ? 0.38 : 0.22)), lineWidth: 0.8)
            }
            for angle in stride(from: 0.0, to: 360.0, by: 30) {
                let a = angle * .pi / 180
                var line = Path()
                line.move(to: center)
                line.addLine(to: CGPoint(x: center.x + radius*cos(a), y: center.y + radius*sin(a)))
                ctx.stroke(line, with: .color(green.opacity(0.14)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
            }
        }
    }
}
