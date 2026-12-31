import SwiftUI
import SwiftData
import Charts

private typealias Palette = BugChaserPalette

private extension OutbreakRadar {
    var tint: Color {
        switch state {
        case .elevated, .sustained: ActivityLevel.high.color
        case .accelerating: Palette.forecast
        case .easing: Palette.blueAccent
        case .typical: Palette.greenAccent
        default: Palette.muted
        }
    }
    var explanation: String {
        switch state {
        case .elevated: "This week exceeded at least 90% of comparable weeks."
        case .sustained: "At least two weeks in a row exceeded the seasonal threshold."
        case .accelerating: "Two consecutive increases, with a larger second step. This week exceeded at least 75% of comparable weeks."
        case .easing: "The reading fell below the threshold after a high week."
        case .typical: "This week’s reading is below the seasonal threshold for unusually high activity."
        case .stale: "The newest report is more than 14 days old."
        case .sparse:
            if latest.value == nil {
                "Fewer than two days sampled this week."
            } else {
                "Comparable weeks available: \(latest.baseline.count). At least 12 are needed."
            }
        }
    }
    func formatted(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...2))) + (id.isRegional ? "%" : "")
    }
}

struct OutbreakRadarView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var size
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.scenePhase) private var phase
    @State private var results: [OutbreakRadar]?
    @State private var failed = false
    @State private var scope = Scope.all
    @State private var info = false
    private enum Scope: String, CaseIterable { case all = "All", kern = "Kern", regional = "Regional" }

    static var previewing: Bool {
        #if targetEnvironment(simulator)
        LocalStore.testing && ProcessInfo.processInfo.arguments.contains("-RadarPreview")
        #else
        false
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Source", selection: $scope) {
                    ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                if failed {
                    ContentUnavailableView("Couldn’t read reports", systemImage: "exclamationmark.triangle",
                                           description: Text("Pull down to try again."))
                } else if let results {
                    let filtered = results.filter { scope == .all || $0.id.isRegional == (scope == .regional) }
                    if filtered.isEmpty {
                        ContentUnavailableView("No saved reports", systemImage: "chart.xyaxis.line",
                                               description: Text("Pull down to refresh these sources."))
                    } else {
                        summary(filtered)
                        group("Seasonal signals", filtered.filter { $0.state.priority < 3 })
                        group("No flag", filtered.filter { $0.state == .typical })
                        group("Insufficient data", filtered.filter { $0.state.priority == 4 })
                    }
                } else { ProgressView("Comparing weeks…").frame(maxWidth: .infinity) }
                Text("Flags describe unusual observations. They don’t confirm an outbreak or estimate personal risk.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            .padding(18).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .background(Palette.canvas).foregroundStyle(Palette.ink)
        .navigationTitle("Outbreak Radar").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("How Outbreak Radar works", systemImage: "info.circle") { info = true }
        }
        .sheet(isPresented: $info) { RadarGuide() }
        .task(id: service.isRefreshing) { if !service.isRefreshing { load() } }
        .onChange(of: phase) { if phase == .active { load() } }
        .refreshable {
            if !LocalStore.testing { try? await service.refresh(into: context) }
            load()
        }
    }

    private func load() {
        let now = Date.now
        failed = false
        #if targetEnvironment(simulator)
        if Self.previewing {
            results = OutbreakRadar.scan(Self.examples(now), now: now)
            return
        }
        #endif
        do {
            results = OutbreakRadar.scan(try ComparisonHistory(context: context, now: now).values, now: now)
        } catch { failed = true }
    }

    private func summary(_ rows: [OutbreakRadar]) -> some View {
        let count = rows.filter { $0.state.high }.count
        let eligible = rows.filter { $0.state.priority < 4 }.count
        return VStack(alignment: .leading, spacing: 9) {
            Text(Self.previewing ? "EXAMPLE DATA" : "SEASONAL CHECK")
                .font(.caption.bold()).tracking(1.4).foregroundStyle(Color(red: 0.54, green: 0.94, blue: 0.82))
            Text(eligible == 0 ? "Awaiting data" : "\(count) unusually high")
                .font(.system(.title2, design: .serif, weight: .bold))
            Text("\(eligible) of \(rows.count) series assessed").font(.subheadline)
        }
        .foregroundStyle(.white).padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, size >= .xLarge ? 0 : 110)
        .background(alignment: .trailing) {
            if size < .xLarge { RadarDial().frame(width: 96, height: 96).padding(.trailing, 8) }
        }
        .background(LinearGradient(colors: [Color(red: 0.04, green: 0.19, blue: 0.20),
                                            Color(red: 0.02, green: 0.32, blue: 0.29)],
                                   startPoint: .leading, endPoint: .trailing), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func group(_ title: String, _ rows: [OutbreakRadar]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading(title)
                ForEach(rows) { row in
                    NavigationLink { RadarDetail(row: row) } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(row.id.name).font(.headline)
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                            }
                            Text("\(row.source) · \(SampleDay.label(row.latest.date, year: row.state == .stale))")
                                .font(.subheadline).foregroundStyle(Palette.muted)
                            if row.state.priority == 4 {
                                Text(row.explanation).font(.footnote).foregroundStyle(Palette.muted)
                            } else {
                                HStack {
                                    Text(row.state.rawValue).font(.subheadline.bold()).foregroundStyle(row.tint)
                                    Spacer()
                                    if !size.isAccessibilitySize {
                                        RadarPlot(row: row, compact: true).frame(width: 108, height: 32)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                        }.reportCard().contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("radar." + row.id.rawValue)
                }
            }
        }
    }

    #if targetEnvironment(simulator)
    private static func examples(_ now: Date) -> [ReportMix.Series: [DailyPoint]] {
        let curves: [ReportMix.Series: [Double]] = [
            .influenzaA: [12, 16, 14, 11, 15, 19, 18, 22, 21, 26, 39, 56],
            .rsv: [11, 8, 10, 15, 19, 18, 22, 24, 21, 16, 18, 26],
            .covid19: [14, 16, 19, 13, 16, 17, 12, 13, 15, 18, 16, 14],
            .norovirus: [10, 14, 12, 17, 16, 21, 19, 20, 24, 22, 25, 38],
            .hmpv: [9, 12, 13, 15, 19, 25, 30, 36, 40, 37, 32, 21],
            .rotavirus: [9, 8, 11, 14, 12, 13, 15, 11, 12, 16, 17, 15]
        ]
        var data: [ReportMix.Series: [DailyPoint]] = [:]
        for (key, curve) in curves {
            for week in 0..<172 {
                let level = week < 12 ? curve[11 - week] : Double(10 + (week * 7) % 19)
                for day in key.isRegional ? [0] : [0, 3] {
                    let date = SampleDay.offset(-7 * week - day - (key.isRegional ? 5 : 1), from: now)
                    data[key, default: []].append(DailyPoint(date: date, value: key.isRegional ? level / 3 : level))
                }
            }
        }
        return data
    }
    #endif
}

private struct RadarDial: View {
    var body: some View {
        ZStack {
            ForEach(1...4, id: \.self) { ring in
                Circle().stroke(.mint.opacity(0.38), lineWidth: 1).scaleEffect(Double(ring) / 4)
            }
            Rectangle().fill(.mint.opacity(0.3)).frame(height: 1)
            Rectangle().fill(.mint.opacity(0.3)).frame(width: 1)
            Circle().fill(AngularGradient(colors: [.clear, .mint.opacity(0.6), .clear],
                                          center: .center, startAngle: .degrees(-120), endAngle: .degrees(-28)))
            ForEach([CGPoint(x: 22, y: -19), CGPoint(x: -29, y: 15), CGPoint(x: 12, y: 29)], id: \.x) { point in
                Circle().fill(.mint).frame(width: 6, height: 6).shadow(color: .mint, radius: 5)
                    .offset(x: point.x, y: point.y)
            }
        }.accessibilityHidden(true)
    }
}

private struct RadarPlot: View {
    let row: OutbreakRadar
    var compact = false
    var body: some View {
        Chart(row.weeks) { week in
            if let value = week.value {
                BarMark(x: .value("Week", week.date), y: .value("Observed", value))
                    .foregroundStyle(week.high ? ActivityLevel.high.color : Palette.greenAccent)
                    .cornerRadius(compact ? 2 : 4)
            }
            if !compact, let median = week.median {
                PointMark(x: .value("Week", week.date), y: .value("Seasonal median", median))
                    .symbol(.diamond).symbolSize(44).foregroundStyle(Palette.blueAccent)
            }
        }
        .chartXScale(domain: SampleDay.offset(-81, from: row.latest.date)...SampleDay.offset(4, from: row.latest.date))
        .chartXAxis(.hidden).chartYAxis(compact ? .hidden : .visible)
    }
}

private struct RadarDetail: View {
    let row: OutbreakRadar
    @Environment(SurveillanceDataService.self) private var service
    @State private var selection: Date?
    @State private var info = false
    var body: some View {
        let week = row.weeks.nearest(to: selection ?? row.latest.date, by: \.date) ?? row.latest
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if OutbreakRadarView.previewing { Text("Example data").font(.headline).foregroundStyle(Palette.greenAccent) }
                Text(row.source).foregroundStyle(Palette.muted)
                ReportTitle(row.state.rawValue)
                Text(row.explanation)
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeading("Last 12 weeks")
                    Text(row.id.isRegional ? "Lab positivity (%)" : "Copies per million PMMoV").font(.subheadline)
                    RadarPlot(row: row).frame(height: 190)
                        .chartXSelection(value: $selection)
                        .chartOverlay { proxy in
                            GeometryReader { geo in
                                if let frame = proxy.plotFrame, let x = proxy.position(forX: week.date) {
                                    Rectangle().fill(Palette.ink.opacity(0.16))
                                        .frame(width: 24).position(x: geo[frame].minX + x, y: geo.size.height / 2)
                                }
                            }.allowsHitTesting(false)
                        }
                    HStack {
                        Text(SampleDay.label(row.weeks[0].date, year: false))
                        Spacer()
                        Text(SampleDay.label(row.latest.date, year: false))
                    }.font(.caption).foregroundStyle(Palette.muted)
                    Divider()
                    Text("Week ending \(SampleDay.label(week.date))").font(.headline)
                    LabeledContent("Observed", value: row.formatted(week.value))
                    LabeledContent {
                        Text(row.formatted(week.median))
                    } label: {
                        Label("Seasonal median", systemImage: "diamond.fill").foregroundStyle(Palette.blueAccent)
                    }
                    if let rank = week.rank {
                        let below = week.baseline.filter { $0 < (week.value ?? 0) }.count
                        Text("Higher than \(below) of \(week.baseline.count) comparable weeks (\(rank.formatted(.percent.precision(.fractionLength(1))))).")
                            .font(.subheadline)
                    } else { Text("No comparison for this week.").font(.subheadline) }
                    Text("Tap a bar to inspect a week. Orange bars exceeded at least 90% of comparable weeks.")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }.reportCard()
                if !OutbreakRadarView.previewing {
                    let watched = service.watchlist.watched.contains(row.id)
                    Button {
                        if watched { service.watchlist.watched.remove(row.id) }
                        else { service.watchlist.watched.insert(row.id) }
                    } label: {
                        Label(watched ? "Remove from watchlist" : "Add to watchlist", systemImage: watched ? "star.fill" : "star")
                    }.buttonStyle(.bordered)
                }
            }.padding(18).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .navigationTitle(row.id.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("How to read the chart", systemImage: "info.circle") { info = true }
        }
        .background(Palette.canvas).foregroundStyle(Palette.ink)
        .sheet(isPresented: $info) { RadarGuide() }
    }
}

private struct RadarGuide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Seasonal comparison") {
                    Text("Each week is compared with the same week plus or minus four weeks, 52, 104 and 156 weeks earlier. At least 12 of those 27 weeks must be available. Ties don’t count as lower readings.")
                    Text("Kern wastewater uses the mean of daily site averages on at least two sampled days per week. Regional labs use published weekly positivity, including three-week averages in the Western U.S.")
                }
                Section("Reading the signals") {
                    Text("Unusually high means the value exceeds at least 90% of comparable weeks. Two high weeks in a row count as sustained. A drop below the threshold after a high week is easing.")
                    Text("Accelerating means two increases in a row with a larger second increase and a value above at least 75% of comparable weeks.")
                    Text("These are app rules. Sampling changes can affect results. Regional signals don’t establish conditions in Kern County.")
                }
                Section("Coverage") {
                    Text("Radar checks saved reports independently of dashboard filters. It skips examples, future dates, forecasts and missing weeks. Reports older than 14 days don’t receive flags.")
                    Text("Measles detections and cumulative Valley fever counts use different measures and are excluded. Use the watchlist to enable alerts for unusually high readings.")
                }
            }
            .navigationTitle("How Outbreak Radar works").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
