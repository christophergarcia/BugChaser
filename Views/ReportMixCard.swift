import Charts
import SwiftData
import SwiftUI

/// Keep model reads on the context that owns them. A filter change reuses the last
/// saved snapshot, so changing the time range doesn't fault in every record again.
private struct ReportSnapshot: Sendable {
    let syncDates: [Date?]
    let input: ReportMix.Input

    init(container: ModelContainer, syncDates: [Date?]) throws {
        let context = ModelContext(container)
        self.syncDates = syncDates
        input = try ReportMix.Input(
            records: context.fetch(FetchDescriptor<SurveillanceRecord>()),
            measlesDays: context.fetch(FetchDescriptor<MeaslesDay>()),
            valleyReports: context.fetch(FetchDescriptor<ValleyFeverReport>()),
            regionalWeeks: context.fetch(FetchDescriptor<RegionalWeek>()))
    }
}

struct ReportMixCard: View {
    @Environment(\.modelContext) private var context
    @Environment(SurveillanceDataService.self) private var service
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var snapshot: ReportSnapshot?
    @State private var mix: ReportMix?
    @Binding var scope: ReportMix.Scope
    @State private var period = ReportMix.Period.quarter
    @State private var selected: ReportMix.Series?
    @State private var detectionsOnly = false
    @State private var showingGuide = false
    @State private var failed = false

    private struct Request: Equatable, Sendable {
        let syncDates: [Date?]
        let hidden: Set<ReportMix.Series>
        let scope: ReportMix.Scope
        let period: ReportMix.Period
        let detectionsOnly: Bool
    }

    private var request: Request {
        // Keep filters responsive on the saved snapshot while the feeds finish refreshing.
        let dates = (service.isRefreshing ? snapshot?.syncDates : nil)
            ?? ([service.lastSyncedDate, service.measlesSyncedDate, service.valleyFeverSyncedDate]
                + CDCRegionalFeed.allCases.map { service.regionalSyncedDates[$0] })
        return Request(syncDates: dates, hidden: service.dashboard.hidden, scope: scope, period: period,
                       detectionsOnly: scope.showsDetections && detectionsOnly)
    }

    var body: some View {
        let query = request
        VStack(alignment: .leading, spacing: 12) {
            heading
            if failed {
                Text("Couldn’t load saved reports.").foregroundStyle(BugChaserPalette.muted)
                Button("Try again") { failed = false }.frame(minHeight: 44)
            } else if let mix, mix.hidden == query.hidden {
                let slice = mix.slices.first { $0.series == selected }
                let layout = textSize >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    if mix.total > 0 {
                        ReportPie(mix: mix, selection: slice, select: select)
                    } else {
                        Text(mix.detectionsOnly && mix.end != nil
                             ? "No detections in this period." : "No reports for this source.")
                            .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                    }
                    filters(sites: mix.sites)
                }
                if !mix.hidden.isEmpty {
                    if mix.total == 0 {
                        Button("Show all dashboard reports") { service.dashboard.hidden = [] }
                            .frame(minHeight: 44)
                    } else {
                        Label("Showing your dashboard selection", systemImage: "line.3.horizontal.decrease")
                            .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                    }
                }
                if mix.scope.showsDetections {
                    Toggle("Detection days only", isOn: $detectionsOnly)
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                        .accessibilityIdentifier("mix.detections")
                }
                if mix.end != nil {
                    legend(mix)
                    if slice == nil {
                        Text(mix.detectionsOnly
                             ? "Each disease counts once per day detected."
                             : "One report per disease per day with data, including negative tests.")
                            .font(.footnote).foregroundStyle(BugChaserPalette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let slice {
                        Divider()
                        detail(slice, mix: mix)
                    }
                }
            } else {
                ProgressView("Loading reports")
                    .frame(maxWidth: .infinity, minHeight: 320)
            }
            NavigationLink {
                TrendComparisonView(preferred: selected)
            } label: {
                HStack {
                    Label("Compare trends", systemImage: "chart.xyaxis.line")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .font(.subheadline.bold()).foregroundStyle(BugChaserPalette.greenAccent)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(BugChaserPalette.greenAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityIdentifier("compare.open")
        }
        .reportCard()
        .onChange(of: scope) { _, newScope in
            if !newScope.showsDetections { detectionsOnly = false }
        }
        .sheet(isPresented: $showingGuide) { ReportGuide() }
        .task(id: failed ? nil : query) {
            guard !failed else { return }
            await update(query)
        }
    }

    private func update(_ query: Request) async {
        let cached = snapshot?.syncDates == query.syncDates ? snapshot : nil
        if cached != nil, mix?.hidden == query.hidden, mix?.scope == query.scope, mix?.period == query.period,
           mix?.detectionsOnly == query.detectionsOnly { return }
        let container = context.container
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let saved = try cached ?? ReportSnapshot(container: container, syncDates: query.syncDates)
                return (saved, ReportMix(input: saved.input, scope: query.scope, period: query.period,
                                         detectionsOnly: query.detectionsOnly, hidden: query.hidden))
            }.value
            guard !Task.isCancelled else { return }
            snapshot = result.0
            mix = result.1
            selected = nil
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private var heading: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(mix?.detectionsOnly == true ? "Detection days by disease" : "Reports by disease")
                    .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let start = mix?.start, let end = mix?.end {
                    let sameYear = SampleDay.calendar.isDate(start, equalTo: end, toGranularity: .year)
                    Text("\(SampleDay.label(start, year: !sameYear)) – \(SampleDay.label(end))")
                        .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                }
            }
            Spacer(minLength: 0)
            if let mix, mix.hidden == service.dashboard.hidden, mix.total > 0, let start = mix.start, let end = mix.end {
                ReportShareButton(title: mix.detectionsOnly ? "Detection days by disease" : "Reports by disease") {
                    MixArtwork(mix: mix, start: start, end: end)
                }
                .labelStyle(.iconOnly).frame(width: 44)
            }
            Button { showingGuide = true } label: {
                Image(systemName: "questionmark.circle").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("How reports are counted")
            .accessibilityIdentifier("mix.guide")
        }
    }

    private func filters(sites: [String]) -> some View {
        VStack(spacing: 10) {
            Menu {
                Picker("Source", selection: $scope) {
                    ForEach([ReportMix.Scope.all, .kern, .regional, .wastewater], id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                    if !sites.isEmpty {
                        Section("Wastewater sites") {
                            ForEach(sites, id: \.self) { site in
                                Text(site).tag(ReportMix.Scope.site(site))
                            }
                        }
                    }
                }
            } label: {
                filterLabel("Source", value: scope.title)
            }
            .accessibilityLabel("Report source")
            .accessibilityValue(scope.title)
            .accessibilityIdentifier("mix.source")

            Menu {
                Picker("Period", selection: $period) {
                    ForEach(ReportMix.Period.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
            } label: {
                filterLabel("Period", value: period.rawValue)
            }
            .accessibilityLabel("Report period")
            .accessibilityValue(period.rawValue)
            .accessibilityIdentifier("mix.period")
        }
    }

    private func filterLabel(_ label: String, value: String) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(BugChaserPalette.muted)
                Text(value).font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.caption2.bold())
        }
        .foregroundStyle(BugChaserPalette.greenAccent)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(BugChaserPalette.greenAccent.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
    }

    private func select(_ series: ReportMix.Series?) {
        selected = selected == series ? nil : series
    }

    private func legend(_ mix: ReportMix) -> some View {
        let single = textSize >= .xLarge
        let columns = single ? 1 : 2
        return Grid(horizontalSpacing: 12, verticalSpacing: 0) {
            ForEach(0..<((mix.slices.count + columns - 1) / columns), id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = row * columns + column
                        if index < mix.slices.count {
                            legendButton(mix.slices[index], in: mix, single: single)
                        } else {
                            Color.clear.frame(height: 0).gridCellUnsizedAxes(.vertical)
                        }
                    }
                }
            }
        }
    }

    private func legendButton(_ slice: ReportMix.Slice, in mix: ReportMix, single: Bool) -> some View {
        let active = selected == slice.series
        return Button { select(slice.series) } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(slice.count > 0 ? slice.series.color : Color.clear)
                    .overlay { if slice.count == 0 { Circle().strokeBorder(BugChaserPalette.muted) } }
                    .frame(width: 10, height: 10)
                Text(single ? slice.series.name : slice.series.shortName)
                    .font(single ? .body : .subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(slice.exampleOnly ? "Example" : slice.count.formatted())
                    .font(slice.exampleOnly ? .caption : .subheadline.weight(.semibold))
                    .foregroundStyle(slice.exampleOnly ? BugChaserPalette.muted : BugChaserPalette.ink)
                    .monospacedDigit().fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(BugChaserPalette.ink)
            .padding(.horizontal, 5)
            .padding(.vertical, textSize.isAccessibilitySize ? 9 : 4)
            .frame(minHeight: 44)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(slice.series.color, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(slice.series.name)
        .accessibilityValue(mix.summary(for: slice))
        .accessibilityHint(active ? "Clear selection" : "Show report details")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(slice.series) }
        .accessibilityIdentifier("mix.legend.\(slice.series.rawValue)")
    }

    private func detail(_ slice: ReportMix.Slice, mix: ReportMix) -> some View {
        NavigationLink {
            slice.series.destination
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(slice.series.name).font(.headline).foregroundStyle(BugChaserPalette.greenAccent)
                    Text(mix.summary(for: slice))
                    if let latest = slice.latest {
                        Text("Latest report · \(SampleDay.label(latest))")
                    }
                    if let detections = slice.detections {
                        Text("Detected on \(detections) of \(slice.reportDays) reporting days")
                    }
                }
                .font(.subheadline).foregroundStyle(BugChaserPalette.muted)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(BugChaserPalette.greenAccent)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open the full disease chart")
        .accessibilityIdentifier("mix.detail")
    }
}

private struct ReportPie: View {
    let mix: ReportMix
    let selection: ReportMix.Slice?
    let select: (ReportMix.Series?) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    private var totalLabel: String {
        if mix.detectionsOnly { return mix.total == 1 ? "detection" : "detections" }
        return mix.total == 1 ? "report" : "reports"
    }

    private var spokenValue: String {
        if let selection { return "\(selection.series.name), \(mix.summary(for: selection))" }
        if mix.detectionsOnly { return mix.total == 1 ? "1 detection day" : "\(mix.total) detection days" }
        return mix.total == 1 ? "1 report" : "\(mix.total) reports"
    }

    var body: some View {
        let plotted = mix.slices.filter { $0.count > 0 }
        let size: CGFloat = textSize >= .xxLarge ? 200 : 146
        // Pull the other slices inward without shrinking the opening around the percentage.
        let innerRadius = size * 0.61 / 2
        Chart(plotted) { slice in
            SectorMark(angle: .value("Reports", Double(slice.count)),
                       innerRadius: .fixed(innerRadius),
                       outerRadius: .ratio(selection == nil || selection == slice ? 1 : 0.90),
                       angularInset: plotted.count == 1 ? 0 : min(1, 50 * slice.share))
                .foregroundStyle(slice.series.color)
        }
        .chartLegend(.hidden)
        .chartGesture { proxy in
            // A tap leaves vertical swipes to the dashboard scroll view.
            SpatialTapGesture().onEnded { tap in
                let radius = hypot(tap.location.x - size / 2, tap.location.y - size / 2)
                if radius < innerRadius {
                    select(nil)
                } else if radius <= size / 2,
                          let value = proxy.value(atAngle: proxy.angle(at: tap.location), as: Double.self),
                          let slice = mix.slice(at: value) {
                    select(slice.series)
                }
            }
        }
        .overlay {
            VStack(spacing: 0) {
                if let selection {
                    // Leave a clear margin inside the ring even for decimal percentages.
                    Text(selection.percentage)
                        .font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                        .frame(width: size * 0.44)
                } else {
                    Text(mix.total.formatted())
                        .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                    Text(totalLabel)
                        .font(.caption).foregroundStyle(BugChaserPalette.muted)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: size * 0.55)
            .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("mix.chart")
        .accessibilityLabel(mix.detectionsOnly ? "Detection days by disease" : "Reports by disease")
        .accessibilityValue(spokenValue)
        .accessibilityHint("Adjust to explore diseases or choose a name below.")
        .accessibilityAdjustableAction { direction in
            let current = selection.flatMap { plotted.firstIndex(of: $0) }
            let next: Int
            switch direction {
            case .increment: next = (current ?? -1) + 1
            case .decrement: next = (current ?? plotted.count) - 1
            @unknown default: return
            }
            select(plotted.indices.contains(next) ? plotted[next].series : nil)
        }
    }
}

private extension ReportMix.Slice {
    var percentage: String {
        if count > 0 && share < 0.001 { return "<0.1%" }
        return share.formatted(.percent.precision(.fractionLength(0...1)))
    }
}

private extension ReportMix {
    func summary(for slice: Slice) -> String {
        if slice.exampleOnly { return "Example only. Excluded from totals." }
        if slice.reportDays == 0 { return "No reports in this period" }
        if slice.count == 0 { return "No detections in this period" }
        let unit = detectionsOnly ? (slice.count == 1 ? "detection day" : "detection days")
                                  : (slice.count == 1 ? "report" : "reports")
        return "\(slice.count.formatted()) \(unit) · \(slice.percentage) of total"
    }
}

private extension ReportMix.Series {
    var shortName: String {
        switch self {
        case .influenzaA: "Flu A"
        case .influenzaB: "Flu B"
        case .rhinovirusEnterovirus: "Rhino / EV"
        case .respiratoryAdenovirus: "Resp. adeno"
        case .entericAdenovirus: "Enteric adeno"
        default: name
        }
    }

    var color: Color {
        switch self {
        case .covid19: BugChaserPalette.blueAccent
        case .influenzaA: BugChaserPalette.greenAccent
        case .influenzaB: BugChaserPalette.adaptive(0x678027, 0xBFD86E)
        case .rsv: BugChaserPalette.adaptive(0xB95414, 0xFFA464)
        case .measles: Pathogen.measles.accent
        case .valleyFever: BugChaserPalette.adaptive(0x936E08, 0xF5CB50)
        case .norovirus: BugChaserPalette.adaptive(0x714CB6, 0xBBA3FF)
        case .rhinovirusEnterovirus: BugChaserPalette.adaptive(0x177A94, 0x5DCBDF)
        case .hmpv: BugChaserPalette.adaptive(0x9A3C1E, 0xFFAE82)
        case .respiratoryAdenovirus: BugChaserPalette.adaptive(0x4957AE, 0xACB4FF)
        case .rotavirus: BugChaserPalette.adaptive(0x246D38, 0x88DD87)
        case .entericAdenovirus: BugChaserPalette.adaptive(0x983F83, 0xF8A4E0)
        case .norovirusGII: BugChaserPalette.adaptive(0x9E418F, 0xEB94DA)
        case .rhinovirus: BugChaserPalette.adaptive(0x52588E, 0xAFBCFA)
        }
    }

    @ViewBuilder var destination: some View {
        switch self {
        case .valleyFever: ValleyFeverDetailView()
        case .hmpv: RegionalTrendDetail(feed: .hmpv)
        case .respiratoryAdenovirus: RegionalTrendDetail(feed: .respiratoryAdenovirus)
        case .rotavirus: RegionalTrendDetail(feed: .rotavirus)
        case .entericAdenovirus: RegionalTrendDetail(feed: .entericAdenovirus)
        case .norovirus: RegionalTrendDetail(feed: .norovirus)
        case .rhinovirusEnterovirus: RegionalTrendDetail(feed: .rhinovirusEnterovirus)
        case .covid19: PathogenDetailView(pathogen: .covid19)
        case .influenzaA: PathogenDetailView(pathogen: .influenzaA)
        case .influenzaB: PathogenDetailView(pathogen: .influenzaB)
        case .rsv: PathogenDetailView(pathogen: .rsv)
        case .measles: PathogenDetailView(pathogen: .measles)
        case .norovirusGII: PathogenDetailView(pathogen: .norovirus)
        case .rhinovirus: PathogenDetailView(pathogen: .rhinovirus)
        }
    }
}

private struct ReportGuide: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionHeading("What the slices mean")
                    Text("Each slice counts the days a disease had a report. A larger slice means more frequent reporting. You can’t use its size to compare how many people are sick.")
                    Text("We count each disease once a day, even when several sites report. A negative test counts. Examples, forecasts and withheld numbers don’t.")
                    SectionHeading("Comparing sources")
                    Text("Kern County includes wastewater tests and Valley fever reports. Regional labs cover enteric viruses in the Western U.S. and respiratory viruses in HHS Region 9. Enteric and respiratory adenovirus are separate reports.")
                    Text("The period ends on the latest report for your source. Select a slice or a name to see its latest date and open the full chart.")
                    SectionHeading("Local wastewater")
                    Text("Pick a site to see its own samples. The reports don’t identify ZIP codes. Countywide measles results stay in the wastewater view.")
                    Text("Turn on Detection days only to count days with at least one reading above zero or a positive measles test. A disease with no tests has no slice.")
                }
                .frame(maxWidth: 580, alignment: .leading)
                .padding(22)
            }
            .background(BugChaserPalette.canvas)
            .foregroundStyle(BugChaserPalette.ink)
            .navigationTitle("Reports by disease")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
