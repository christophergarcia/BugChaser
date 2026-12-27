import Charts
import SwiftUI

extension Pathogen {
    var accent: Color {
        switch self {
        case .measles: BugChaserPalette.adaptive(0xA33156, 0xFC92B5)
        case .covid19, .rsv, .norovirus: BugChaserPalette.blueAccent
        case .influenzaA, .influenzaB, .rhinovirus: BugChaserPalette.greenAccent
        }
    }
}

extension ActivityLevel {
    var color: Color {
        switch self {
        case .low: BugChaserPalette.greenAccent
        case .moderate: BugChaserPalette.adaptive(0x825F00, 0xEFCA71)
        case .high: BugChaserPalette.adaptive(0xA64B14, 0xFFAF7B)
        case .veryHigh: BugChaserPalette.adaptive(0xB33152, 0xFF92AF)
        }
    }
}

enum BugChaserPalette {
    static let greenAccent = adaptive(0x00745E, 0x6CDAC0)
    static let blueAccent = adaptive(0x24649D, 0x8CC6FF)
    static let canvas = adaptive(0xFCFCF9, 0x101616)
    static let ink = adaptive(0x122B30, 0xF2F6F4)
    static let muted = adaptive(0x566764, 0xA8B8B7)
    static let border = adaptive(0xD8DFDB, 0x34413F)
    static let forecast = adaptive(0x985307, 0xFFBB6D)

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in rgb(traits.userInterfaceStyle == .dark ? dark : light) })
    }
}

extension View {
    func reportCard() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(BugChaserPalette.adaptive(0xFFFFFF, 0x192321), in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(BugChaserPalette.border) }
    }
}

struct ReportTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(.largeTitle, design: .serif, weight: .bold))
            .foregroundStyle(BugChaserPalette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SectionHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.title2.bold())
            .foregroundStyle(BugChaserPalette.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

extension Text {
    func reportName() -> some View {
        self.font(.headline).foregroundStyle(BugChaserPalette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ReportRow<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.caption.bold()).frame(width: 8)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .foregroundStyle(BugChaserPalette.muted)
        .multilineTextAlignment(.leading)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ReportSummary: View {
    let title: String
    let result: String
    var color = BugChaserPalette.ink

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).reportName()
                Spacer(minLength: 0)
                Text(result).font(.headline).foregroundStyle(color)
            }.fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).reportName()
                Text(result).font(.headline).foregroundStyle(color)
            }
        }
    }
}

struct ActivityLabel: View {
    let level: ActivityLevel?
    let example: Bool

    var body: some View {
        Text((example ? "Example · " : "") + (level?.title ?? "Limited history"))
            .font(.subheadline.weight(.medium))
            .foregroundStyle(example ? BugChaserPalette.muted : level?.color ?? BugChaserPalette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct HistoryPicker: View {
    @Binding var timeframe: Timeframe

    var body: some View {
        Picker("History", selection: $timeframe) {
            ForEach(Timeframe.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

struct ReadingDate: View {
    let label: String
    let date: Date
    var forecast = false

    var body: some View {
        Text("\(label) · \(SampleDay.label(date))")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(forecast ? BugChaserPalette.forecast : BugChaserPalette.muted)
    }
}

struct ReportValue: View {
    let value: String
    var forecast = false

    var body: some View {
        Text(value)
            .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
            .foregroundStyle(forecast ? BugChaserPalette.forecast : BugChaserPalette.ink)
            .minimumScaleFactor(0.7)
    }
}

struct SignalPlot: ChartContent {
    let points: [DailyPoint]
    let color: Color

    var body: some ChartContent {
        ForEach(points) { point in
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

    var body: some ChartContent {
        RuleMark(x: .value("Forecast boundary", forecast.anchorDate))
            .foregroundStyle(BugChaserPalette.forecast.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        AreaMark(x: .value("Forecast date", forecast.anchorDate),
                 yStart: .value("Lower bound", forecast.anchorPerMillion),
                 yEnd: .value("Upper bound", forecast.anchorPerMillion),
                 series: .value("Series", "ForecastBand"))
            .foregroundStyle(BugChaserPalette.forecast.opacity(0.15))
        ForEach(forecast.points) { point in
            AreaMark(x: .value("Forecast date", point.date),
                     yStart: .value("Lower bound", point.lowerPerMillion),
                     yEnd: .value("Upper bound", point.upperPerMillion),
                     series: .value("Series", "ForecastBand"))
                .foregroundStyle(BugChaserPalette.forecast.opacity(0.15))
        }
        let curve = [(date: forecast.anchorDate, value: forecast.anchorPerMillion)]
            + forecast.points.map { (date: $0.date, value: $0.perMillion) }
        ForEach(curve, id: \.date) { pt in
            LineMark(x: .value("Forecast date", pt.date),
                     y: .value("Predicted concentration", pt.value),
                     series: .value("Series", "Predicted"))
                .foregroundStyle(BugChaserPalette.forecast)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 4]))
        }
    }
}

struct ForecastLegend: View {
    let actualColor: Color
    var actualLabel = "Samples"
    var predictedLabel = "6-month forecast · 80% range"

    var body: some View {
        // Each key gets its own line and can wrap beside the forecast switch.
        VStack(alignment: .leading, spacing: 6) {
            actual
            predicted
        }
        .fixedSize(horizontal: false, vertical: true)
        .font(.footnote)
        .foregroundStyle(BugChaserPalette.muted)
    }

    private var actual: some View {
        HStack(spacing: 6) {
            Capsule().fill(actualColor).frame(width: 16, height: 3)
            Text(actualLabel)
        }
    }

    private var predicted: some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                Capsule().fill(BugChaserPalette.forecast).frame(width: 6, height: 2)
                Capsule().fill(BugChaserPalette.forecast).frame(width: 6, height: 2)
            }
            Text(predictedLabel)
        }
    }
}

struct ForecastDisclaimer: View {
    let methodology: ForecastMethodology
    var example = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How the forecast works")
                .font(.headline)
                .foregroundStyle(BugChaserPalette.ink)
                .accessibilityAddTraits(.isHeader)
            if example {
                Text("This six-month forecast uses example values. The shaded band shows the model’s 80% prediction interval.")
            } else {
                Text(methodology.disclaimer)
            }
            DisclosureGroup("Method and references") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(methodology.methodName).fontWeight(.medium)
                    ForEach(methodology.references) { ref in
                        Link(destination: ref.url) {
                            Label(ref.title, systemImage: "arrow.up.right")
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(BugChaserPalette.greenAccent)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fontWeight(.medium)
            .foregroundStyle(BugChaserPalette.greenAccent)
        }
        .font(.subheadline)
        .foregroundStyle(BugChaserPalette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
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
    let refreshing: Bool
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
                    if reduceMotion || !refreshing {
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
                .background { county.fill(BugChaserPalette.greenAccent.opacity(0.16)) }
                .overlay {
                    county.stroke(BugChaserPalette.greenAccent.opacity(0.9),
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
            .fill(BugChaserPalette.greenAccent)
            .colorEffect(ShaderLibrary.radarSweep(.float(radius), .float(turn), .float(reduceMotion ? 0.7 : 0.16)))
    }

    private func grid(center: CGPoint, radius: CGFloat) -> some View {
        Canvas { ctx, size in
            let green = BugChaserPalette.greenAccent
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

struct ForecastControl: View {
    @Binding var showForecast: Bool
    let actualColor: Color
    let actualLabel: String

    var body: some View {
        Toggle(isOn: $showForecast) {
            if showForecast {
                ForecastLegend(actualColor: actualColor, actualLabel: actualLabel)
            } else {
                Text("Show 6-month forecast").font(.subheadline)
            }
        }
        .tint(BugChaserPalette.greenAccent)
        .accessibilityIdentifier("history.forecast")
        .accessibilityLabel("Show 6-month forecast")
    }
}

// Leave vertical scrolling to the enclosing scroll view, including over the plot.
extension View {
    func historySelection<Value: Plottable>(_ selection: Binding<Value?>) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    let frame = geometry[plot]
                    let select: (CGPoint) -> Void = { location in
                        let x = min(max(0, location.x - frame.minX), frame.width)
                        if let value = proxy.value(atX: x, as: Value.self) { selection.wrappedValue = value }
                    }
                    Color.clear.contentShape(Rectangle())
                        .simultaneousGesture(SpatialTapGesture().onEnded { select($0.location) })
                        .simultaneousGesture(DragGesture(minimumDistance: 36).onChanged { drag in
                            if abs(drag.translation.width) > abs(drag.translation.height) {
                                select(drag.location)
                            }
                        })
                }
            }
        }
    }
}
