import Charts
import SwiftUI

enum WatchPalette {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let canvas = adaptive(0xF3F5F0, 0x101815)
    static let surface = adaptive(0xFFFFFF, 0x1A2420)
    static let ink = adaptive(0x182F29, 0xEDF5EE)
    static let muted = adaptive(0x546961, 0xADBEB2)
    static let border = adaptive(0xDCE4DA, 0x354139)
    static let pine = adaptive(0x1A5345, 0x95DAB9)
    static let lime = Color(red: 0.78, green: 0.93, blue: 0.59)
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(.caption2, design: .monospaced).weight(.semibold))
            .tracking(1.1)
    }
}

struct WatchPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(WatchPalette.border, lineWidth: 1) }
    }
}

struct PathogenIcon: View {
    let pathogen: Pathogen
    var body: some View {
        Image(systemName: pathogen.symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(pathogen.accent)
            .frame(width: 32, height: 32)
            .background(pathogen.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

struct ActivityBadge: View {
    let level: ActivityLevel?
    let example: Bool
    var body: some View {
        let color = level?.color ?? WatchPalette.muted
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
            AreaMark(x: .value("Sample date", point.date), y: .value("Copies per million PMMoV", point.perMillion))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.24), color.opacity(0.015)],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Sample date", point.date), y: .value("Copies per million PMMoV", point.perMillion))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        if points.count == 1, let point = points.first {
            PointMark(x: .value("Sample date", point.date), y: .value("Copies per million PMMoV", point.perMillion))
                .foregroundStyle(color)
        }
    }
}

// Decorative instrument face, drawn at the available resolution in both appearances.
struct RadarArtwork: View {
    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width * 0.85, y: size.height * 0.45)
            let radius = size.height * 0.85
            let green = WatchPalette.lime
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
            var sweep = Path()
            sweep.move(to: center)
            sweep.addArc(center: center, radius: radius, startAngle: .degrees(193), endAngle: .degrees(227), clockwise: false)
            sweep.closeSubpath()
            ctx.fill(sweep, with: .linearGradient(Gradient(colors: [green.opacity(0.02), green.opacity(0.32)]),
                                                  startPoint: center, endPoint: CGPoint(x: center.x-radius, y: center.y-radius)))
            for (dx, dy, r) in [(-0.38, -0.24, 3.1), (0.15, 0.40, 2.5), (0.36, -0.46, 2.5), (-0.66, 0.28, 2.0)] {
                let p = CGPoint(x: center.x + radius*dx, y: center.y + radius*dy)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r)), with: .color(green))
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x-2*r, y: p.y-2*r, width: 4*r, height: 4*r)),
                           with: .color(green.opacity(0.40)), lineWidth: 0.7)
            }
        }
        .accessibilityHidden(true)
    }
}
