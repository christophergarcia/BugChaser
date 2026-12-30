import Foundation
import os
import SwiftData
import XCTest
#if !HOST_TESTS
@testable import BugChaser
#endif

@MainActor
final class BugChaserTests: XCTestCase {
    private let anchor = SampleDay.parse("2024-03-01")!

    func testRadarUsesSeasonalRanksAndConsecutiveWeeks() throws {
        func scan(_ recent: [Double], gap: Bool = false) throws -> OutbreakRadar {
            let points = (0..<172).compactMap { i -> DailyPoint? in
                if gap && i == 1 { return nil }
                let value = i < recent.count ? recent[i] : Double(10 + (i * 7) % 19)
                return DailyPoint(date: SampleDay.offset(-7 * i, from: anchor), value: value)
            }
            return try XCTUnwrap(OutbreakRadar(.norovirus, points: points, now: anchor))
        }
        let high = try scan([40, 36])
        XCTAssertEqual(high.latest.baseline.count, 27)
        XCTAssertEqual(high.latest.rank, 1)
        XCTAssertEqual(high.state, .sustained)
        XCTAssertEqual(try scan([40, 36], gap: true).state, .elevated)
        XCTAssertEqual(try scan([26, 18, 16]).state, .accelerating)
        XCTAssertEqual(try scan([21, 40]).state, .easing)
        XCTAssertEqual(try scan([10, 10]).latest.rank, 0)
    }

    func testRadarRejectsStaleSparseAndIncompatibleData() throws {
        let points = (0..<172).map { i in
            DailyPoint(date: SampleDay.offset(-7 * i, from: anchor), value: i == 0 ? 40 : 5)
        }
        XCTAssertNil(OutbreakRadar(.measles, points: points, now: anchor))
        XCTAssertNil(OutbreakRadar(.valleyFever, points: points, now: anchor))
        XCTAssertEqual(OutbreakRadar(.covid19, points: points, now: anchor)?.state, .sparse)
        XCTAssertEqual(OutbreakRadar(.hmpv, points: Array(points.prefix(60)), now: anchor)?.state, .sparse)
        let paired = points + points.map { DailyPoint(date: SampleDay.offset(-3, from: $0.date), value: $0.value) }
        XCTAssertEqual(OutbreakRadar(.rsv, points: paired, now: SampleDay.offset(14, from: anchor))?.state, .elevated)
        XCTAssertEqual(OutbreakRadar(.rsv, points: paired, now: SampleDay.offset(15, from: anchor))?.state, .stale)
        XCTAssertNil(OutbreakRadar(.rsv, points: [points[0]], now: SampleDay.offset(-1, from: anchor)))
    }

    func testRadarOnlyAlertsForNewHighReports() throws {
        let suite = "RadarTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try store()
        let context = container.mainContext
        let list = Watchlist(defaults: defaults)
        list.watched = [.hmpv]
        list.enabled = true
        list.radarOnly = true
        XCTAssertTrue(Watchlist(defaults: defaults).radarOnly)
        for i in 1...171 {
            context.insert(RegionalWeek(feed: .hmpv, date: SampleDay.offset(-7 * i, from: anchor), percent: 5))
        }
        let before = try XCTUnwrap(list.baseline(in: context, now: anchor))
        context.insert(RegionalWeek(feed: .hmpv, date: anchor, percent: 12))
        XCTAssertEqual(try list.changes(since: before, in: context, now: anchor).map(\.0), [.hmpv])
        let after = try XCTUnwrap(list.baseline(in: context, now: anchor))
        XCTAssertTrue(try list.changes(since: after, in: context, now: anchor).isEmpty)
        XCTAssertTrue(try list.changes(since: before, in: context, now: SampleDay.offset(15, from: anchor)).isEmpty)
    }

    func testWastewaterActivity() throws {
        let data = try XCTUnwrap(WastewaterActivity.bundled)
        for pathogen in [Pathogen.covid19, .influenzaA, .rsv] {
            let weeks = data.weeks(for: pathogen, timeframe: .month)
            XCTAssertEqual(weeks.count, 5)
            let end = try XCTUnwrap(weeks.last)
            XCTAssertEqual(SampleDay.iso(end), "2026-12-05")
            for area in WastewaterActivity.Area.allCases {
                XCTAssertNotNil(data.reading(pathogen, area, end))
            }
        }
        let date = try XCTUnwrap(SampleDay.parse("2026-12-05"))
        XCTAssertEqual(data.reading(.influenzaA, .kern, date), 17.05)
        XCTAssertEqual(data.reading(.influenzaA, .national, date), 5.555)
        XCTAssertTrue(data.weeks(for: .influenzaB, timeframe: .year).isEmpty)
        XCTAssertThrowsError(try WastewaterActivity(data: Data("{}".utf8)))
    }

    private func store() throws -> ModelContainer {
        try ModelContainer(for: SurveillanceRecord.self, MeaslesDay.self, ValleyFeverReport.self, RegionalWeek.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private func twoWindows(old: Double, new: Double) -> [DailyPoint] {
        (0..<28).map { i in DailyPoint(date: SampleDay.offset(i - 27, from: anchor), value: i < 14 ? old : new) }
    }

    func testDashboardSettingsPersistWithoutChangingWatchlist() {
        let suite = "Dashboard-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = SurveillanceDataService(defaults: defaults)
        XCTAssertTrue(service.dashboard.hidden.isEmpty)
        service.watchlist.watched = [.rsv, .norovirus]
        service.dashboard.hidden = [.rsv, .norovirus, .valleyFever]
        let reopened = SurveillanceDataService(defaults: defaults)
        XCTAssertEqual(reopened.dashboard.hidden, [.rsv, .norovirus, .valleyFever])
        XCTAssertEqual(reopened.watchlist.watched, [.rsv, .norovirus])
        let local = mixRecord(.norovirus, 0)
        XCTAssertEqual(reopened.dashboard.wastewater(in: [local]), [.covid19, .influenzaA, .influenzaB, .norovirus])
        reopened.dashboard.hidden = []
        XCTAssertTrue(DashboardSettings(defaults: defaults).hidden.isEmpty)
    }

    func testDashboardExclusionsRecomputeTotalsAndDateWindow() {
        let records = [mixRecord(.covid19, -100), mixRecord(.covid19, -99), mixRecord(.rsv, 0)]
        let input = ReportMix.Input(records: records)
        let mix = ReportMix(input: input, hidden: [.rsv, .measles])
        XCTAssertEqual(mix.end, SampleDay.offset(-99, from: anchor))
        XCTAssertEqual(mix.total, 2)
        XCTAssertEqual(mix.slice(at: 0)?.share, 1)
        XCTAssertFalse(mix.slices.contains { $0.series == .rsv || $0.series == .measles })
        let empty = ReportMix(input: input, hidden: Set(ReportMix.Series.allCases))
        XCTAssertEqual(empty.total, 0)
        XCTAssertTrue(empty.slices.isEmpty)
        XCTAssertNil(empty.end)
        XCTAssertEqual(ReportMix(input: input).end, anchor)
    }

    func testSamplingAreasMatchAliasesAndExcludeCountyAndExampleData() throws {
        let other = mixRecord(.influenzaB, 0, site: SamplingArea.east.rawValue)
        other.county = "Other"
        let records = [mixRecord(.covid19, 0, site: "06029-001-01-00-00"),
                       mixRecord(.covid19, -1, site: "Kern (East Bakersfield) "),
                       mixRecord(.influenzaA, 0, site: "BKERSFLD_P3"),
                       mixRecord(.influenzaB, 0, site: SamplingArea.east.rawValue, example: true),
                       mixRecord(.rsv, 0, site: "Kern County Aggregate"), other]
        let east = SamplingArea.east.observations(in: records)
        XCTAssertEqual(east.map(\.pathogen), [.covid19])
        XCTAssertEqual(east.first?.points.count, 2)
        XCTAssertEqual(SamplingArea.west.observations(in: records).map(\.pathogen), [.influenzaA])
        XCTAssertNil(SamplingArea(label: "Kern County Aggregate"))
        XCTAssertNil(SamplingArea(label: "Unmapped"))
        let input = ReportMix.Input(records: records, measlesDays: [MeaslesDay(date: anchor, detected: true)])
        let mix = ReportMix(input: input, scope: .site(SamplingArea.east.rawValue))
        XCTAssertEqual(mix.total, 2)
        XCTAssertEqual(mix.slices.map(\.series), [.covid19])
        XCTAssertEqual(SamplingArea(label: "06029-002-01-00-00"), .west)
    }

    func testComparisonHistoryUsesObservedUnitsAndExcludesExamples() throws {
        let container = try store()
        let context = container.mainContext
        context.insert(mixRecord(.covid19, 0, site: "East", value: 0.000002))
        context.insert(mixRecord(.covid19, 0, site: "West", value: 0.000004))
        context.insert(mixRecord(.influenzaA, 0, example: true))
        context.insert(mixRecord(.rsv, 1))
        context.insert(mixRecord(.norovirus, -1))
        context.insert(MeaslesDay(date: anchor, detected: false))
        context.insert(RegionalWeek(feed: .norovirus, date: anchor, percent: 4.7))
        context.insert(ValleyFeverReport(.init(cutoff: anchor, cases: nil)))
        let history = try ComparisonHistory(context: context, now: anchor)
        XCTAssertEqual(history.available, [.covid19, .measles, .norovirus, .norovirusGII])
        XCTAssertEqual(try XCTUnwrap(history.values[.covid19]?.first?.value), 3, accuracy: 0.00001)
        XCTAssertEqual(history.values[.measles]?.first?.value, 0)
        XCTAssertEqual(history.values[.norovirus]?.first?.value, 4.7)
    }

    func testComparisonSharesRangeAndLeavesMissingWeeksEmpty() throws {
        let previous = SampleDay.offset(-364, from: anchor)
        let values: [ReportMix.Series: [DailyPoint]] = [
            .norovirus: [DailyPoint(date: previous, value: 1),
                         DailyPoint(date: SampleDay.offset(-14, from: anchor), value: 2),
                         DailyPoint(date: anchor, value: 3)],
            .rsv: [DailyPoint(date: SampleDay.offset(-30, from: anchor), value: 10)]
        ]
        let chart = try XCTUnwrap(TrendComparison(values: values, first: .norovirus, second: .rsv,
                                                timeframe: .month, yearsBack: 1))
        XCTAssertEqual(chart.range, SampleDay.offset(-29, from: anchor)...anchor)
        XCTAssertEqual(chart.panels[0].current.map(\.segment), [0, 1])
        XCTAssertEqual(chart.panels[0].earlier.first?.position, anchor)
        XCTAssertEqual(chart.panels[0].earlier.first?.observation.date, previous)
        XCTAssertEqual(chart.dates, [SampleDay.offset(-14, from: anchor), anchor])
        XCTAssertTrue(chart.panels[1].current.isEmpty)
        XCTAssertTrue(chart.panels[1].earlier.isEmpty)
        let plain = try XCTUnwrap(TrendComparison(values: values, first: .rsv, second: .norovirus,
                                                timeframe: .quarter, yearsBack: 0))
        XCTAssertEqual(plain.panels[0].current.count, 1)
        XCTAssertTrue(plain.panels[1].earlier.isEmpty)
    }

    func testSeasonalDatesRespectLeapDaysAndMonthEnds() {
        let leap = SampleDay.parse("2024-02-29")!
        let prior = SampleDay.parse("2023-02-28")!
        XCTAssertNil(TrendComparison.align(leap, for: .measles, years: 1))
        XCTAssertEqual(TrendComparison.align(prior, for: .rsv, years: 1), SampleDay.parse("2024-02-28"))
        XCTAssertEqual(TrendComparison.align(prior, for: .valleyFever, years: 1), leap)
        XCTAssertEqual(TrendComparison.align(leap, for: .valleyFever, years: 2), SampleDay.parse("2026-02-28"))
        XCTAssertEqual(TrendComparison.align(prior, for: .covid19, years: 3), SampleDay.parse("2026-02-28"))
    }

    func testWidgetUsesObservedSelectedReportsAndExpiresOnUTCBoundaries() throws {
        let container = try store()
        let context = container.mainContext
        context.insert(mixRecord(.covid19, -15, value: 5))
        context.insert(mixRecord(.covid19, 0, value: 1))
        context.insert(mixRecord(.rsv, 0, example: true))
        context.insert(mixRecord(.influenzaA, 1))
        context.insert(MeaslesDay(date: SampleDay.offset(-1, from: anchor), detected: true))
        context.insert(ValleyFeverReport(.init(cutoff: SampleDay.offset(-25, from: anchor), cases: 5)))
        let readings = try WatchReading.readings(in: context)
        let all = WidgetSnapshot(readings: readings, watched: [], now: anchor)
        XCTAssertFalse(all.watching)
        XCTAssertEqual(all.ordered(at: anchor).map(\.id), ["measles", "covid19", "valleyFever"])
        XCTAssertEqual(all.ordered(at: anchor).first?.label(at: anchor), "Detected")
        let later = SampleDay.offset(14, from: anchor)
        XCTAssertEqual(all.ordered(at: later).map(\.id), ["covid19", "valleyFever", "measles"])
        XCTAssertEqual(all.ordered(at: later).last?.label(at: later), "Older report")
        let focused = WidgetSnapshot(readings: readings, watched: [.covid19], now: anchor)
        XCTAssertTrue(focused.watching)
        XCTAssertEqual(focused.items.map(\.status), ["Falling"])
        XCTAssertTrue(try XCTUnwrap(focused.items.first).inlineLabel(at: anchor).contains("↘"))
        XCTAssertEqual(focused.items.first?.inlineLabel(at: SampleDay.offset(15, from: anchor)),
                       "COVID-19 · Older report")
        XCTAssertEqual(focused.items.first?.label(at: later), "Falling")
        XCTAssertEqual(focused.items.first?.label(at: SampleDay.offset(15, from: anchor)), "Older report")
        XCTAssertTrue(WidgetSnapshot(readings: readings, watched: [.rsv], now: anchor).items.isEmpty)
    }

    func testWidgetSnapshotReplacesCorruptFileAndSkipsUnchangedWrites() throws {
        #if os(iOS)
        let folder = try XCTUnwrap(WidgetSnapshot.location).deletingLastPathComponent()
        #else
        let folder = FileManager.default.temporaryDirectory
        #endif
        let url = folder.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("invalid".utf8).write(to: url)
        XCTAssertNil(WidgetSnapshot.read(from: url))
        let initial = WidgetSnapshot(readings: [:], watched: [], now: anchor)
        XCTAssertTrue(try initial.save(to: url))
        XCTAssertFalse(try initial.save(to: url))
        let watched = WidgetSnapshot(readings: [:], watched: [.norovirus], now: anchor)
        XCTAssertTrue(try watched.save(to: url))
        XCTAssertEqual(WidgetSnapshot.read(from: url), watched)
    }

    func testWatchlistPersistsAndOnlyAlertsForNewWatchedRises() throws {
        let suite = "WatchTests-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try store()
        let context = container.mainContext
        context.insert(mixRecord(.covid19, -15))
        context.insert(mixRecord(.covid19, -1))
        context.insert(mixRecord(.influenzaA, 0, example: true))
        context.insert(MeaslesDay(date: SampleDay.offset(-1, from: anchor), detected: false))
        let list = Watchlist(defaults: defaults)
        list.watched = [.covid19, .influenzaA]
        XCTAssertNil(list.baseline(in: context))
        list.enabled = true
        let saved = Watchlist(defaults: defaults)
        XCTAssertEqual(saved.watched, list.watched)
        let before = try XCTUnwrap(saved.baseline(in: context))
        XCTAssertNil(before[.influenzaA])
        context.insert(mixRecord(.covid19, 0, value: 3))
        context.insert(MeaslesDay(date: anchor, detected: true))
        XCTAssertEqual(try saved.changes(since: before, in: context, now: anchor).map(\.0), [.covid19])
        let current = try XCTUnwrap(saved.baseline(in: context))
        saved.repeatRises = true
        XCTAssertTrue(try saved.changes(since: current, in: context, now: anchor).isEmpty)
        XCTAssertTrue(Watchlist(defaults: defaults).repeatRises)
        saved.watched = []
        XCTAssertTrue(try saved.changes(since: before, in: context, now: anchor).isEmpty)
    }

    func testAlertFreshnessAndRepeatBoundaries() {
        let rise = WatchReading(date: anchor, rising: true, detail: "")
        let prior = WatchReading(date: SampleDay.offset(-1, from: anchor), rising: true, detail: "")
        XCTAssertFalse(rise.qualifies(for: .measles, after: nil, repeatRises: true, now: anchor))
        XCTAssertFalse(rise.qualifies(for: .measles, after: prior, repeatRises: false, now: anchor))
        for day in [-1, 0, 14, 15, 45, 46] {
            let now = SampleDay.offset(day, from: anchor)
            XCTAssertEqual(rise.qualifies(for: .measles, after: prior, repeatRises: true, now: now),
                           (0...14).contains(day))
            XCTAssertEqual(rise.qualifies(for: .valleyFever, after: prior, repeatRises: true, now: now),
                           (0...45).contains(day))
        }
    }

    func testWatchReadingsRespectFeedIntervals() throws {
        let container = try store()
        let context = container.mainContext
        context.insert(MeaslesDay(date: anchor, detected: true))
        for feed in CDCRegionalFeed.allCases {
            let prior = SampleDay.offset(feed == .norovirus ? -7 : -14, from: anchor)
            context.insert(RegionalWeek(feed: feed, date: prior, percent: 2))
            context.insert(RegionalWeek(feed: feed, date: anchor, percent: 3))
        }
        context.insert(ValleyFeverReport(.init(cutoff: SampleDay.parse("2023-03-01")!, cases: 1)))
        context.insert(ValleyFeverReport(.init(cutoff: anchor, cases: 2)))
        let reports = try WatchReading.readings(in: context)
        XCTAssertEqual(reports[.measles]?.rising, true)
        XCTAssertEqual(reports[.norovirus]?.rising, true)
        XCTAssertNil(reports[.rhinovirusEnterovirus]?.rising)
        XCTAssertEqual(reports[.valleyFever]?.rising, true)
    }

    func testReportMixUsesOneRealReportPerSeriesAndDay() {
        let earlier = SampleDay.offset(-1, from: anchor)
        let later = SampleDay.offset(1, from: anchor)
        let input = ReportMix.Input(
            records: [
                mixRecord(.covid19, 0, site: "East", value: 0),
                mixRecord(.covid19, 0, site: "West"),
                mixRecord(.influenzaA, -1, site: "East"),
                mixRecord(.influenzaB, 12, site: "Illustration", example: true),
                mixRecord(.rsv, -1, site: "West"),
                mixRecord(.measles, -1, site: "West", value: 0)
            ],
            measlesDays: [MeaslesDay(date: earlier, detected: true), MeaslesDay(date: anchor, detected: false)],
            valleyReports: [ValleyFeverReport(.init(cutoff: earlier, cases: 14_000)),
                            ValleyFeverReport(.init(cutoff: later, cases: nil))],
            regionalWeeks: [RegionalWeek(feed: .norovirus, date: later, percent: 100),
                            RegionalWeek(feed: .rhinovirusEnterovirus, date: anchor, percent: 0)])
        let all = ReportMix(input: input)
        XCTAssertEqual(all.end, later)
        XCTAssertEqual(all.sites, ["East", "West"])
        XCTAssertEqual(all.slices.map(\.series), [.covid19, .influenzaA, .influenzaB, .rsv, .measles,
                                                 .valleyFever] + CDCRegionalFeed.allCases.map(\.series))
        XCTAssertEqual(all.slices.map(\.count), [1, 1, 0, 1, 2, 1, 1, 1, 0, 0, 0, 0])
        XCTAssertEqual(all.total, 8)
        XCTAssertEqual(all.slices.filter(\.exampleOnly).map(\.series), [.influenzaB])
        XCTAssertTrue(all.slices.allSatisfy { $0.detections == nil })
        XCTAssertEqual(all.slice(at: 2)?.series, .rsv)
        XCTAssertEqual(all.slice(at: 3)?.share, 0.25)
        XCTAssertEqual(all.slice(at: 4.999)?.latest, anchor)
        XCTAssertNil(all.slice(at: 8))
        XCTAssertNil(all.slice(at: -1))
        XCTAssertNil(all.slice(at: .nan))

        let county = ReportMix(input: input, scope: .kern)
        XCTAssertEqual(county.end, anchor)
        XCTAssertEqual(county.total, 6)
        let local = ReportMix(input: input, scope: .wastewater)
        XCTAssertEqual(local.slices.map(\.detections), [1, 1, nil, 1, 1])
        let east = ReportMix(input: input, scope: .site("East"))
        XCTAssertEqual(east.slices.map(\.series), [.covid19, .influenzaA])
        XCTAssertEqual(east.slices.map(\.detections), [0, 1])
        let regional = ReportMix(input: input, scope: .regional)
        XCTAssertEqual(regional.slices.map(\.series), CDCRegionalFeed.allCases.map(\.series))
        XCTAssertEqual(regional.total, 2)
    }

    func testReportMixFiltersUnsupportedRowsAndKeepsLocalAndRegionalVirusesSeparate() {
        let other = mixRecord(.covid19, 1, site: "Elsewhere")
        other.county = "Other"
        let invalid = ReportMix.Input(
            records: [other, mixRecord(.rsv, 1, value: .infinity), mixRecord(.influenzaA, 1, value: -1),
                      mixRecord(.covid19, 1, site: " "), mixRecord(.influenzaB, 1, example: true)],
            valleyReports: [ValleyFeverReport(.init(cutoff: anchor, cases: -1))],
            regionalWeeks: [RegionalWeek(feed: .norovirus, date: anchor, percent: 101)])
        let empty = ReportMix(input: invalid)
        XCTAssertTrue(empty.sites.isEmpty)
        XCTAssertNil(empty.start)
        XCTAssertNil(empty.end)
        XCTAssertNil(empty.slice(at: 0))
        XCTAssertEqual(empty.total, 0)
        XCTAssertTrue(empty.slices.allSatisfy { $0.count == 0 && $0.share == 0 && $0.latest == nil })

        let input = ReportMix.Input(
            records: [mixRecord(.norovirus, 0), mixRecord(.rhinovirus, 0), mixRecord(.influenzaB, 0),
                      mixRecord(.influenzaB, 1, example: true)],
            regionalWeeks: CDCRegionalFeed.allCases.map { RegionalWeek(feed: $0, date: anchor, percent: 3) })
        let all = ReportMix(input: input)
        XCTAssertEqual(all.slices.filter { $0.count > 0 }.map(\.series),
                       [.influenzaB] + CDCRegionalFeed.allCases.map(\.series) + [.norovirusGII, .rhinovirus])
        XCTAssertFalse(all.slices.contains(where: \.exampleOnly))
        XCTAssertEqual(all.total, 9)
    }

    func testDetectionMixKeepsDatesAndTestedDaysAcrossSitesAndModes() {
        let input = ReportMix.Input(
            records: [
                mixRecord(.covid19, -1, site: "West"),
                mixRecord(.covid19, -1, site: "East", value: 0),
                mixRecord(.covid19, 0, site: "East", value: 0),
                mixRecord(.rsv, 0, site: "East", value: 0),
                mixRecord(.rsv, -30, site: "East")
            ],
            measlesDays: [MeaslesDay(date: anchor, detected: false),
                          MeaslesDay(date: SampleDay.offset(-2, from: anchor), detected: true)])
        let all = ReportMix(input: input, scope: .wastewater, period: .month)
        let detected = ReportMix(input: input, scope: .wastewater, period: .month, detectionsOnly: true)
        XCTAssertTrue(detected.detectionsOnly)
        XCTAssertEqual(detected.start, all.start)
        XCTAssertEqual(detected.end, anchor)
        XCTAssertEqual(detected.slices.map(\.latest), all.slices.map(\.latest))
        XCTAssertEqual(detected.slices.map(\.reportDays), all.slices.map(\.count))
        XCTAssertEqual(detected.slices.map(\.count), [1, 0, 0, 0, 1])
        XCTAssertEqual(detected.total, 2)
        XCTAssertEqual(detected.slice(at: 0)?.share, 0.5)
        XCTAssertEqual(detected.slice(at: 0)?.latest, anchor)
        XCTAssertEqual(detected.slice(at: 1)?.series, .measles)

        let east = ReportMix(input: input, scope: .site("East"), period: .month, detectionsOnly: true)
        XCTAssertTrue(east.detectionsOnly)
        XCTAssertNil(east.slice(at: 0))
        XCTAssertEqual(east.total, 0)
        XCTAssertEqual(east.slices.map(\.reportDays), [2, 1])
        XCTAssertTrue(east.slices.allSatisfy { $0.detections == 0 && $0.share == 0 && $0.latest == anchor })
        XCTAssertEqual(ReportMix(input: input, scope: .site("East"), period: .month).total, 3)
        XCTAssertEqual(ReportMix(input: input, scope: .site("West"), detectionsOnly: true).total, 1)
        for scope in [ReportMix.Scope.all, .regional, .kern] {
            XCTAssertEqual(ReportMix(input: input, scope: scope, detectionsOnly: true),
                           ReportMix(input: input, scope: scope))
        }
    }

    func testReportMixUsesInclusiveUTCDaysAndScopeSpecificHistory() {
        let times = [0, -29, -30, -89, -90, -365, -366]
        let records = times.map { mixRecord(.covid19, $0) }
        let duplicate = mixRecord(.covid19, 0, site: "West")
        duplicate.sampleDate = anchor.addingTimeInterval(86_399)
        let input = ReportMix.Input(records: records + [duplicate, mixRecord(.rsv, -400, site: "North")])
        XCTAssertEqual(ReportMix(input: input, period: .month).total, 2)
        XCTAssertEqual(ReportMix(input: input, period: .quarter).total, 4)
        XCTAssertEqual(ReportMix(input: input, period: .year).total, 6)
        XCTAssertEqual(ReportMix(input: input, period: .all).total, 8)
        XCTAssertEqual(ReportMix(input: input, period: .all).start, SampleDay.offset(-400, from: anchor))
        let north = ReportMix(input: input, scope: .site("North"))
        XCTAssertEqual(north.end, SampleDay.offset(-400, from: anchor))
        XCTAssertEqual(north.total, 1)
        XCTAssertEqual(north.sites, ["East", "North", "West"])
    }

    private func mixRecord(_ pathogen: Pathogen, _ offset: Int, site: String = "East",
                           value: Double = 1, example: Bool = false) -> SurveillanceRecord {
        SurveillanceRecord(Sample(pathogen: pathogen, sampleDate: SampleDay.offset(offset, from: anchor),
                                  normalizedConcentration: value, sewershed: site, isExample: example))
    }

    func testSparklineUsesElapsedTimeAndStableZeroBaseline() {
        let start = SampleDay.offset(-4, from: anchor)
        let first = DailyPoint(date: start, value: 0)
        let peak = DailyPoint(date: SampleDay.offset(-1, from: anchor), value: 1)
        let last = DailyPoint(date: anchor, value: 0.5)
        XCTAssertEqual(TrendAnalyzer.sparkline([first, peak, last], start: start, end: anchor),
                       [CGPoint(x: 0, y: 1), CGPoint(x: 0.75, y: 0), CGPoint(x: 1, y: 0.5)])
        XCTAssertEqual(TrendAnalyzer.sparkline([first], start: start, end: anchor), [CGPoint(x: 0, y: 1)])
        XCTAssertTrue(TrendAnalyzer.sparkline([last], start: anchor, end: anchor).isEmpty)
    }

    func testSeedCovers120CalendarDaysForBundledPathogens() throws {
        let samples = try SurveillanceDataService.decodeSeed()
        let bundled: Set<Pathogen> = [.covid19, .influenzaA, .rsv]
        XCTAssertEqual(Set(samples.map(\.pathogen)), bundled)
        XCTAssertEqual(Set(samples.map(\.id)).count, samples.count)
        XCTAssertTrue(samples.allSatisfy { $0.county == "Kern" && $0.normalizedConcentration.isFinite && $0.normalizedConcentration >= 0 })
        for pathogen in bundled {
            let rows = samples.filter { $0.pathogen == pathogen }
            let first = try XCTUnwrap(rows.map(\.sampleDate).min())
            let last = try XCTUnwrap(rows.map(\.sampleDate).max())
            XCTAssertEqual(last, SampleDay.offset(119, from: first))
            XCTAssertTrue(rows.allSatisfy { SampleDay.parse(SampleDay.iso($0.sampleDate)) == $0.sampleDate })
            XCTAssertTrue(rows.allSatisfy { !$0.isExample })
        }
        XCTAssertNil(SampleDay.parse("2026-02-30"))
        XCTAssertNil(SampleDay.parse("2026-1-01"))
    }

    func testMeaslesAppearsFirstWithoutAnInferredActivityLevel() throws {
        let records = try SurveillanceDataService.decodeSeed().map(SurveillanceRecord.init)
        let series = PathogenSeries(.measles, records: records)
        XCTAssertEqual(Pathogen.allCases.first, .measles)
        XCTAssertTrue(series.points.isEmpty)
        XCTAssertFalse(series.isExample)
        XCTAssertNil(series.summary.activity)
        XCTAssertNil(series.summary.direction)
    }

    func testRegionalHistorySeedsExistingInstallIndependentlyOfWastewater() throws {
        let container = try store()
        let context = container.mainContext
        let existing = Sample(pathogen: .rsv, sampleDate: anchor, normalizedConcentration: 0.02, sewershed: "East")
        try SurveillanceDataService.upsert([existing], into: context)
        try SurveillanceDataService.seedIfEmpty(context)
        try SurveillanceDataService.seedIfEmpty(context)
        let local = try context.fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(local.map(\.id), [existing.id])
        XCTAssertTrue(PathogenSeries(.norovirus, records: local).points.isEmpty)
        XCTAssertTrue(PathogenSeries(.rhinovirus, records: local).points.isEmpty)
        for feed in CDCRegionalFeed.allCases {
            let weeks = try context.fetch(feed.descriptor())
            XCTAssertEqual(weeks.count, feed == .rotavirus ? 176 : 209)
            XCTAssertEqual(weeks.last?.date, SampleDay.parse("2026-12-12"))
            let latest: [CDCRegionalFeed: Double] = [.norovirus: 8.73, .rhinovirusEnterovirus: 11.25,
                .hmpv: 1.21, .respiratoryAdenovirus: 1.33, .rotavirus: 1.79, .entericAdenovirus: 2.49]
            XCTAssertEqual(weeks.last?.percent, latest[feed])
            XCTAssertEqual(Set(weeks.map(\.id)).count, weeks.count)
        }
    }

    func testRegionalUpgradeFetchesOnlyNewFeedsAndRetainsOriginalKeys() async throws {
        let container = try store()
        let context = container.mainContext
        let suite = "Upgrade-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        for key in [SurveillanceDataService.syncKey, SurveillanceDataService.measlesSyncKey,
                    SurveillanceDataService.valleyFeverSyncKey, "cdcRegionalSync_yewv-3x24", "cdcRegionalSync_rgnm-fkqb"] {
            prefs.set(anchor, forKey: key)
        }
        try CDCRegionalFeed.norovirus.save([anchor: 3], into: context)
        try CDCRegionalFeed.rhinovirusEnterovirus.save([anchor: 7], into: context)
        try SurveillanceDataService.seedIfEmpty(context)
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "success", requestLog: suite))
        await service.syncOnFirstLaunch(into: context)
        let added: [CDCRegionalFeed] = [.hmpv, .respiratoryAdenovirus, .rotavirus, .entericAdenovirus]
        let urls = PortalStub.takeRequests(for: suite)
        XCTAssertEqual(urls.count, 4)
        XCTAssertEqual(Set(urls), Set(added.map(\.query)))
        XCTAssertEqual(try context.fetch(CDCRegionalFeed.norovirus.descriptor()).map(\.percent), [3])
        XCTAssertEqual(try context.fetch(CDCRegionalFeed.rhinovirusEnterovirus.descriptor()).map(\.percent), [7])
        for feed in added {
            XCTAssertEqual(try context.fetch(feed.descriptor()).map(\.percent), [12.34])
            XCTAssertNotNil(service.regionalSyncedDates[feed])
        }
    }

    func testRegionalSeriesStayDistinctInChartsAlertsAndWidgets() throws {
        let container = try store()
        let context = container.mainContext
        let feeds = CDCRegionalFeed.allCases
        XCTAssertEqual(Set(feeds.map(\.series)).count, 6)
        XCTAssertEqual(Set(feeds.map(\.query)).count, 6)
        XCTAssertEqual(Set(feeds.map(\.source)).count, 2)
        for (index, feed) in feeds.enumerated() {
            let prior = SampleDay.offset(-7, from: anchor)
            try feed.save([prior: 3, anchor: Double(index + 1)], into: context)
        }
        let history = try ComparisonHistory(context: context, now: anchor)
        let readings = try WatchReading.readings(in: context)
        for (index, feed) in feeds.enumerated() {
            XCTAssertEqual(history.values[feed.series]?.last?.value, Double(index + 1))
            XCTAssertEqual(readings[feed.series]?.rising, index + 1 > 3)
            let widget = WidgetSnapshot(readings: readings, watched: [feed.series], now: anchor)
            XCTAssertEqual(widget.items.map(\.name), [feed.name])
            XCTAssertEqual(widget.items.first?.source, feed.region)
            XCTAssertEqual(feed.series.regionalFeed, feed)
        }
        let weeks = try context.fetch(FetchDescriptor<RegionalWeek>())
        let input = ReportMix.Input(regionalWeeks: weeks)
        XCTAssertEqual(ReportMix(input: input, scope: .regional).total, 12)
        XCTAssertEqual(ReportMix(input: input, scope: .kern).total, 0)
        XCTAssertThrowsError(try CDCRegionalFeed.hmpv.decode(Data(#"[{"pathogen":"Adenovirus","level":"Region 9","mmwrweek_end":"2026-12-12","percent_pos":"1.33"}]"#.utf8)))
    }

    func testRegionalDataChecksRegionPathogenAndPercentAndSkipsSuppression() throws {
        let feed = CDCRegionalFeed.rhinovirusEnterovirus
        let row = #"{"pathogen":"RV/EV","level":"Region 9","mmwrweek_end":"2026-12-12T00:00:00.000","percent_pos":"0"}"#
        let suppressed = #"{"pathogen":"RV/EV","level":"Region 9","mmwrweek_end":"2026-12-05","percent_pos":"*"}"#
        let data = Data("[\(row),\(suppressed)]".utf8)
        XCTAssertEqual(try feed.decode(data), [SampleDay.parse("2026-12-12")!: 0])
        XCTAssertThrowsError(try CDCRegionalFeed.norovirus.decode(data))
        XCTAssertThrowsError(try feed.decode(Data("[\(suppressed)]".utf8)))
        for (field, replacement) in [("Region 9", "National"), ("RV/EV", "RSV"), ("2026-12-12", "2026-02-30"),
                                     (#""0""#, #""101""#), (#""0""#, #""-1""#)] {
            let invalid = row.replacingOccurrences(of: field, with: replacement)
            XCTAssertThrowsError(try feed.decode(Data("[\(invalid)]".utf8)))
        }
    }

    func testRegionalRefreshKeepsFailedFeedAndUpdatesOtherReports() async throws {
        let container = try store()
        let context = container.mainContext
        let suite = "Regional-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let norovirus = CDCRegionalFeed.norovirus
        let respiratory = CDCRegionalFeed.rhinovirusEnterovirus
        prefs.set(anchor, forKey: norovirus.syncKey)
        try norovirus.save([anchor: 4.2], into: context)
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "norovirusUnavailable"))
        do { try await service.refresh(into: context); XCTFail("Expected norovirus failure") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertEqual(try context.fetch(norovirus.descriptor()).map(\.percent), [4.2])
        XCTAssertEqual(try context.fetch(respiratory.descriptor()).map(\.percent), [12.34])
        XCTAssertNotNil(service.lastSyncedDate)
        let restored = SurveillanceDataService(defaults: prefs)
        XCTAssertEqual(restored.regionalSyncedDates[norovirus], anchor)
        XCTAssertNotNil(restored.regionalSyncedDates[respiratory])
        for sibling in [CDCRegionalFeed.rotavirus, .entericAdenovirus] {
            XCTAssertEqual(try context.fetch(sibling.descriptor()).map(\.percent), [12.34])
            XCTAssertNotNil(restored.regionalSyncedDates[sibling])
        }
    }

    func testRegionalRevisionsStayScopedToTheirFeedAndRejectStaleSnapshots() throws {
        let container = try store()
        let context = container.mainContext
        let earlier = SampleDay.offset(-7, from: anchor)
        let feed = CDCRegionalFeed.norovirus
        try feed.save([earlier: 2, anchor: 4], into: context)
        try CDCRegionalFeed.rhinovirusEnterovirus.save([earlier: 8], into: context)
        try feed.save([anchor: 5], into: context)
        XCTAssertThrowsError(try feed.save([earlier: 3], into: context))
        XCTAssertEqual(try context.fetch(feed.descriptor()).map(\.percent), [5])
        XCTAssertEqual(try context.fetch(CDCRegionalFeed.rhinovirusEnterovirus.descriptor()).map(\.percent), [8])
    }

    func testFirstLaunchSeedsOnlyAnEmptyDatabase() throws {
        let container = try store()
        let context = container.mainContext
        try SurveillanceDataService.seedIfEmpty(context)
        let records = try context.fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(records.count, try SurveillanceDataService.decodeSeed().count)
        let first = try XCTUnwrap(records.first)
        first.normalizedConcentration = 42
        try context.save()
        try SurveillanceDataService.seedIfEmpty(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SurveillanceRecord>()), records.count)
        XCTAssertEqual(first.normalizedConcentration, 42)
    }

    func testFirstLaunchSyncPersistsAllFeedsAndStillAllowsManualRefresh() async throws {
        let container = try store()
        let context = container.mainContext
        let suite = "FirstSync-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let portal = client(mode: "success", requestLog: suite)
        let service = SurveillanceDataService(defaults: prefs, client: portal)
        await service.syncOnFirstLaunch(into: context)
        XCTAssertFalse(service.isRefreshing)
        XCTAssertFalse(service.lastRefreshFailed)
        let first = PortalStub.takeRequests(for: suite)
        XCTAssertFalse(first.isEmpty)

        let reopened = SurveillanceDataService(defaults: prefs, client: portal)
        XCTAssertNotNil(reopened.lastSyncedDate)
        XCTAssertNotNil(reopened.measlesSyncedDate)
        XCTAssertNotNil(reopened.valleyFeverSyncedDate)
        XCTAssertEqual(Set(reopened.regionalSyncedDates.keys), Set(CDCRegionalFeed.allCases))
        await reopened.syncOnFirstLaunch(into: context)
        XCTAssertTrue(PortalStub.takeRequests(for: suite).isEmpty)
        try await reopened.refresh(into: context)
        XCTAssertEqual(Set(PortalStub.takeRequests(for: suite)), Set(first))
    }

    func testFirstLaunchKeepsFailedFeedAndRetriesOnlyThatFeedOnRelaunch() async throws {
        let container = try store()
        let context = container.mainContext
        let suite = "FirstSync-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let feed = CDCRegionalFeed.norovirus
        try feed.save([anchor: 4.2], into: context)
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "norovirusUnavailable", requestLog: suite))
        await service.syncOnFirstLaunch(into: context)
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertFalse(service.isRefreshing)
        XCTAssertNil(service.regionalSyncedDates[feed])
        XCTAssertEqual(try context.fetch(feed.descriptor()).map(\.percent), [4.2])
        XCTAssertTrue(PortalStub.takeRequests(for: suite).contains(feed.query))
        await service.syncOnFirstLaunch(into: context)
        XCTAssertTrue(PortalStub.takeRequests(for: suite).isEmpty, "Reappearing must not repeat a failed sync")

        let reopened = SurveillanceDataService(defaults: prefs, client: client(mode: "success", requestLog: suite))
        XCTAssertNil(reopened.regionalSyncedDates[feed])
        await reopened.syncOnFirstLaunch(into: context)
        XCTAssertEqual(PortalStub.takeRequests(for: suite), [feed.query])
        XCTAssertFalse(reopened.lastRefreshFailed)
        XCTAssertNotNil(reopened.regionalSyncedDates[feed])
        XCTAssertEqual(try context.fetch(feed.descriptor()).map(\.percent), [7.21])
        XCTAssertEqual(reopened.lastSyncedDate, service.lastSyncedDate)
        XCTAssertEqual(reopened.measlesSyncedDate, service.measlesSyncedDate)
        XCTAssertEqual(reopened.valleyFeverSyncedDate, service.valleyFeverSyncedDate)
    }

    func testTrendDirectionsAndInclusiveBoundaries() throws {
        for (new, expected) in [(121.5, TrendDirection.rising), (78.5, .falling), (100, .steady),
                                (115, .steady), (85, .steady), (115.001, .rising), (84.999, .falling)] {
            let summary = TrendAnalyzer.summarize(twoWindows(old: 100, new: new).reversed())
            XCTAssertEqual(summary.direction, expected)
            XCTAssertEqual(try XCTUnwrap(summary.percentChange), new - 100, accuracy: 1e-7)
        }
    }

    func testMissingWindowAndZeroBaseline() {
        XCTAssertNil(TrendAnalyzer.summarize([]).direction)
        XCTAssertNil(TrendAnalyzer.summarize([DailyPoint(date: anchor, value: 3)]).direction)
        let rising = TrendAnalyzer.summarize(twoWindows(old: 0, new: 1))
        XCTAssertEqual(rising.direction, .rising)
        XCTAssertNil(rising.percentChange)
        let zero = TrendAnalyzer.summarize(twoWindows(old: 0, new: 0))
        XCTAssertEqual(zero.direction, .steady)
        XCTAssertEqual(zero.percentChange, 0)
        XCTAssertEqual(zero.activity, .low)
    }

    func testTrendUsesSampleMeansAndIgnoresGapsAndOlderDates() throws {
        let points = [DailyPoint(date: SampleDay.offset(-28, from: anchor), value: 1_000),
                      DailyPoint(date: SampleDay.offset(-27, from: anchor), value: 10),
                      DailyPoint(date: SampleDay.offset(-14, from: anchor), value: 30, sampleCount: 3),
                      DailyPoint(date: SampleDay.offset(-13, from: anchor), value: 20),
                      DailyPoint(date: anchor, value: 40)]
        let summary = TrendAnalyzer.summarize(points)
        XCTAssertEqual(try XCTUnwrap(summary.percentChange), 20, accuracy: 1e-8)
        XCTAssertEqual(summary.direction, .rising)
        XCTAssertEqual(summary.weekAverage, 40)
    }

    func testActivityPercentileBandsUseSevenDayAverage() {
        let historical = (0..<100).map { DailyPoint(date: SampleDay.offset(($0-101)*8, from: anchor), value: Double($0+1)) }
        for (level, value) in [(ActivityLevel.low, 10.0), (.moderate, 55.0), (.high, 84.0), (.veryHigh, 95.0)] {
            let latest = [DailyPoint(date: SampleDay.offset(-6, from: anchor), value: value*2),
                          DailyPoint(date: anchor, value: 0)]
            let summary = TrendAnalyzer.summarize(historical + latest)
            XCTAssertEqual(summary.weekAverage, value)
            XCTAssertEqual(summary.activity, level)
        }
    }

    func testInclusiveTimeframesAreAnchoredToLatestSample() {
        let points = (-420...1).map { DailyPoint(date: SampleDay.offset($0, from: anchor), value: Double($0+421)) }
        for (frame, length) in [(Timeframe.month, 30), (.quarter, 90), (.year, 366)] {
            let filtered = TrendAnalyzer.filter(points.reversed(), timeframe: frame, ending: anchor)
            XCTAssertEqual(filtered.count, length)
            XCTAssertEqual(filtered.first?.date, SampleDay.offset(1-length, from: anchor))
            XCTAssertEqual(filtered.last?.date, anchor)
        }
    }

    func testUpsertUpdatesDuplicateIDsInBatchAndAcrossSaves() throws {
        let container = try store()
        func sample(_ concentration: Double, site: String = "Bakersfield") -> Sample {
            Sample(pathogen: .rsv, sampleDate: anchor, normalizedConcentration: concentration, sewershed: site)
        }
        try SurveillanceDataService.upsert([sample(1), sample(2), sample(5, site: "West")], into: container.mainContext)
        try SurveillanceDataService.upsert([sample(7)], into: container.mainContext)
        let records = try ModelContext(container).fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.first { $0.sewershed == "Bakersfield" }?.normalizedConcentration, 7)
        XCTAssertEqual(PathogenSeries(.rsv, records: records).points.first?.value, 6)
    }

    func testUpgradeRemovesOnlyIllustrationsAndPreservesMeasuredFluB() throws {
        let container = try store()
        try SurveillanceDataService.seedIfEmpty(container.mainContext)
        let measured = Sample(pathogen: .influenzaB, sampleDate: anchor, normalizedConcentration: 0.004, sewershed: "East")
        try SurveillanceDataService.upsert([measured], into: container.mainContext)
        container.mainContext.insert(mixRecord(.influenzaB, -1, example: true))
        try container.mainContext.save()
        try SurveillanceDataService.seedIfEmpty(container.mainContext)
        let records = try ModelContext(container).fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(records.count, try SurveillanceDataService.decodeSeed().count + 1)
        XCTAssertFalse(records.contains(where: \.isExample))
        let series = PathogenSeries(.influenzaB, records: records)
        XCTAssertFalse(series.isExample)
        XCTAssertEqual(series.points, [DailyPoint(date: anchor, value: 0.004)])
        XCTAssertNil(series.summary.direction)
    }

    func testUpgradeSeedsCDCHistoryAlongsideExistingCDPHRecords() throws {
        let container = try store()
        let context = container.mainContext
        let existing = Sample(pathogen: .rsv, sampleDate: anchor, normalizedConcentration: 2, sewershed: "East")
        try SurveillanceDataService.upsert([existing], into: context)
        try SurveillanceDataService.seedIfEmpty(context)
        let days = try context.fetch(FetchDescriptor<MeaslesDay>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(days.last?.date, SampleDay.parse("2026-11-17"))
        XCTAssertEqual(days.last?.detected, false)
        XCTAssertEqual(days.last(where: \.detected)?.date, SampleDay.parse("2026-10-27"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SurveillanceRecord>()), 1)
        try SurveillanceDataService.seedIfEmpty(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MeaslesDay>()), days.count)
    }

    func testCDCDetectionAggregationAndRevisions() throws {
        let mixed = Data(#"[{"sample_collect_date":"2024-03-01","pcr_target_detect":"yes"},{"sample_collect_date":"2024-03-01","pcr_target_detect":"no"}]"#.utf8)
        XCTAssertEqual(try CDCMeaslesClient.decode(mixed), [anchor: true])
        let invalid = Data(#"[{"sample_collect_date":"2024-03-01","pcr_target_detect":"unknown"}]"#.utf8)
        XCTAssertThrowsError(try CDCMeaslesClient.decode(invalid))
        XCTAssertThrowsError(try CDCMeaslesClient.decode(Data("[]".utf8)))
        let container = try store()
        try CDCMeaslesClient.save([anchor: true, SampleDay.offset(-1, from: anchor): false], into: container.mainContext)
        try CDCMeaslesClient.save([anchor: false], into: container.mainContext)
        let days = try ModelContext(container).fetch(FetchDescriptor<MeaslesDay>())
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days.first?.detected, false)
    }

    func testCDCFailurePreservesDatedCacheAndAllowsCDPHRefresh() async throws {
        let container = try store()
        let context = container.mainContext
        try CDCMeaslesClient.save([anchor: true], into: context)
        let suite = "WatchTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(anchor, forKey: "cdcMeaslesLastSyncedDate")
        let service = SurveillanceDataService(defaults: defaults, client: client(mode: "cdcUnavailable"))
        do { try await service.refresh(into: context); XCTFail("Expected CDC refresh to fail") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertNotNil(service.lastSyncedDate)
        XCTAssertEqual(service.measlesSyncedDate, anchor)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MeaslesDay>()).first?.detected, true)
    }

    func testBundledValleyFeverMatchesReportingCutoffs() throws {
        let reports = try ValleyFeverClient.bundledReports().map(ValleyFeverReport.init)
        let latest = try XCTUnwrap(reports.max(by: { $0.cutoff < $1.cutoff }))
        XCTAssertEqual(latest.cutoff, SampleDay.parse("2026-10-31"))
        XCTAssertEqual(latest.cases, 2481)
        let prior = try XCTUnwrap(latest.priorYear(in: reports))
        XCTAssertEqual(prior.cases, 2605)
        XCTAssertEqual(try XCTUnwrap(latest.change(from: prior)), -124.0 / 2605, accuracy: 0.000001)
        let differentPeriod = ValleyFeverReport(.init(cutoff: SampleDay.parse("2025-09-30")!, cases: 100))
        XCTAssertNil(latest.priorYear(in: [differentPeriod]))
        let feb = ValleyFeverReport(.init(cutoff: SampleDay.parse("2025-02-28")!, cases: 35))
        let leap = ValleyFeverReport(.init(cutoff: SampleDay.parse("2024-02-29")!, cases: 0))
        XCTAssertEqual(feb.priorYear(in: [leap])?.cutoff, leap.cutoff)
        XCTAssertNil(feb.change(from: leap))
    }

    func testValleyFeverRefreshUpdatesCacheAndKeepsSuppressionDistinctFromZero() async throws {
        let container = try store()
        let context = container.mainContext
        try SurveillanceDataService.seedIfEmpty(context)
        let suite = "CaseTests-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "success"))
        try await service.refresh(into: context)
        try await service.refresh(into: context)
        let saved = try ModelContext(container).fetch(FetchDescriptor<ValleyFeverReport>(sortBy: [SortDescriptor(\.cutoff)]))
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.last?.cases, 17)
        XCTAssertNil(saved.first?.cases)
        XCTAssertNotNil(service.valleyFeverSyncedDate)
        XCTAssertEqual(SurveillanceDataService(defaults: prefs).valleyFeverSyncedDate, service.valleyFeverSyncedDate)
    }

    func testValleyFeverFailurePreservesPreviousCountsAndSyncTime() async throws {
        let container = try store()
        let context = container.mainContext
        try ValleyFeverClient.save([.init(cutoff: anchor, cases: 9)], into: context)
        let suite = "CaseTests-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set(anchor, forKey: "valleyFeverLastSyncedDate")
        let service = SurveillanceDataService(defaults: prefs, client: client(mode: "incompleteCasePage"))
        do { try await service.refresh(into: context); XCTFail("Expected an incomplete case response to fail") }
        catch { XCTAssertTrue(service.lastRefreshFailed) }
        let rows = try context.fetch(FetchDescriptor<ValleyFeverReport>())
        XCTAssertEqual(rows.map(\.cases), [9])
        XCTAssertEqual(service.valleyFeverSyncedDate, anchor)
        XCTAssertNotNil(service.measlesSyncedDate)
        XCTAssertNotNil(service.lastSyncedDate)
    }

    private func client(mode: String, requestLog: String? = nil) -> CDPHClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PortalStub.self]
        config.httpAdditionalHeaders = ["X-Response-Mode": mode]
        if let requestLog { config.httpAdditionalHeaders?["X-Request-Log"] = requestLog }
        return CDPHClient(session: URLSession(configuration: config), pageSize: 2)
    }

    func testPagedRefreshNormalizesAndMergesSiteDays() async throws {
        let container = try store()
        let suite = "WatchTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = SurveillanceDataService(defaults: defaults, client: client(mode: "success"))
        try await service.refresh(into: container.mainContext)
        let rows = try container.mainContext.fetch(FetchDescriptor<SurveillanceRecord>())
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows.first { $0.pathogen == .norovirus }?.normalizedConcentration, 0.06)
        XCTAssertEqual(rows.first { $0.pathogen == .rhinovirus }?.normalizedConcentration, 0.03)
        XCTAssertEqual(try container.mainContext.fetch(CDCRegionalFeed.norovirus.descriptor()).first?.percent, 7.21)
        let measles = PathogenSeries(.measles, records: rows)
        XCTAssertEqual(measles.points, [DailyPoint(date: anchor, value: 0.04)])
        XCTAssertFalse(measles.isExample)
        XCTAssertEqual(rows.first { $0.pathogen == .covid19 }?.normalizedConcentration, 0.2)
        XCTAssertEqual(rows.first { $0.pathogen == .influenzaB }?.normalizedConcentration, 0.02)
        XCTAssertEqual(rows.first { $0.pathogen == .influenzaB }?.isExample, false)
        XCTAssertNotNil(service.lastSyncedDate)
        XCTAssertNotNil(service.measlesSyncedDate)
        let days = try container.mainContext.fetch(FetchDescriptor<MeaslesDay>())
        XCTAssertEqual(days.first?.detected, false)
        XCTAssertEqual(SurveillanceDataService(defaults: defaults).lastSyncedDate, service.lastSyncedDate)
        XCTAssertFalse(service.isRefreshing)
    }

    func testFailureOnSecondPagePreservesCachedRowsAndLastSync() async throws {
        let container = try store()
        try SurveillanceDataService.seedIfEmpty(container.mainContext)
        let descriptor = FetchDescriptor<SurveillanceRecord>()
        let before = try container.mainContext.fetch(descriptor)
        let values = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0.normalizedConcentration) })
        let suite = "WatchTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(anchor, forKey: "lastSyncedDate")
        let service = SurveillanceDataService(defaults: defaults, client: client(mode: "fail"))
        do { try await service.refresh(into: container.mainContext); XCTFail("Expected network failure") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        let after = try ModelContext(container).fetch(descriptor)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: after.map { ($0.id, $0.normalizedConcentration) }), values)
        XCTAssertEqual(defaults.object(forKey: "lastSyncedDate") as? Date, anchor)
        XCTAssertEqual(service.lastSyncedDate, anchor)
        XCTAssertNotNil(service.measlesSyncedDate)
        XCTAssertTrue(service.lastRefreshFailed)
        XCTAssertFalse(service.isRefreshing)
    }

    func testWastewaterForecastProducesSixMonthDampedTrajectoryAndValidBounds() throws {
        let records = try SurveillanceDataService.decodeSeed().map(SurveillanceRecord.init)
        for pathogen in [Pathogen.covid19, .influenzaA, .rsv] {
            let series = PathogenSeries(pathogen, records: records)
            let forecast = try XCTUnwrap(DiseaseForecaster.forecastWastewater(series.points), "Missing forecast for \(pathogen)")
            XCTAssertEqual(forecast.points.count, DiseaseForecaster.wastewaterHorizonWeeks)
            XCTAssertEqual(forecast.anchorDate, series.points.last?.date)
            XCTAssertEqual(forecast.endDate, SampleDay.offset(DiseaseForecaster.wastewaterHorizonWeeks * 7, from: forecast.anchorDate))
            for point in forecast.points {
                XCTAssertTrue(point.date > forecast.anchorDate)
                XCTAssertTrue(point.value.isFinite && point.value >= 0)
                XCTAssertTrue(point.lower.isFinite && point.lower >= 0)
                XCTAssertTrue(point.upper.isFinite && point.upper >= point.value)
                XCTAssertLessThanOrEqual(point.lower, point.value)
            }
            let firstRatio = (forecast.points.first!.upper + 1e-6) / (forecast.points.first!.lower + 1e-6)
            let lastRatio = (forecast.points.last!.upper + 1e-6) / (forecast.points.last!.lower + 1e-6)
            XCTAssertGreaterThanOrEqual(lastRatio, firstRatio * 0.99)
        }
        // Damping prevents explosive runaway on a sharp upward spike.
        let rising = (0..<60).map { i in
            DailyPoint(date: SampleDay.offset(i - 59, from: anchor), value: 0.00001 * pow(1.03, Double(i)))
        }
        let risingForecast = try XCTUnwrap(DiseaseForecaster.forecastWastewater(rising))
        let earlyStep = risingForecast.points[1].value - risingForecast.points[0].value
        let lateStep = risingForecast.points[25].value - risingForecast.points[24].value
        XCTAssertLessThan(abs(lateStep), abs(earlyStep) + 1e-6)
        // Too few observations returns nil safely.
        XCTAssertNil(DiseaseForecaster.forecastWastewater([DailyPoint(date: anchor, value: 0.001)]))
    }

    func testMeaslesForecastProducesSixMonthEmpiricalBayesProbabilities() throws {
        let bundled = try CDCMeaslesClient.bundledDays().map { MeaslesDay(date: $0.key, detected: $0.value) }
        let forecast = try XCTUnwrap(DiseaseForecaster.forecastMeasles(bundled))
        XCTAssertEqual(forecast.points.count, DiseaseForecaster.forecastMonths)
        XCTAssertEqual(forecast.anchorDate, SampleDay.parse("2026-11-17"))
        for point in forecast.points {
            XCTAssertTrue(point.date > forecast.anchorDate)
            XCTAssertTrue((0.0...1.0).contains(point.probability))
            XCTAssertTrue((0.0...1.0).contains(point.lower))
            XCTAssertTrue((0.0...1.0).contains(point.upper))
            XCTAssertLessThanOrEqual(point.lower, point.probability)
            XCTAssertLessThanOrEqual(point.probability, point.upper)
        }
        let width1 = forecast.points.first!.upper - forecast.points.first!.lower
        let width6 = forecast.points.last!.upper - forecast.points.last!.lower
        XCTAssertGreaterThan(width6, width1)

        // Recency weighting: recent detections produce a higher projected probability than older ones.
        let recentDays = (0..<20).map { i in
            MeaslesDay(date: SampleDay.offset(i * 7 - 140, from: anchor), detected: i >= 16)
        }
        let oldDays = (0..<20).map { i in
            MeaslesDay(date: SampleDay.offset(i * 7 - 140, from: anchor), detected: i < 4)
        }
        let recentForecast = try XCTUnwrap(DiseaseForecaster.forecastMeasles(recentDays))
        let oldForecast = try XCTUnwrap(DiseaseForecaster.forecastMeasles(oldDays))
        XCTAssertGreaterThan(recentForecast.points.first!.probability, oldForecast.points.first!.probability)
        XCTAssertNil(DiseaseForecaster.forecastMeasles([]))
    }

    func testValleyFeverForecastProducesSixMonthSeasonalProjections() throws {
        let reports = try ValleyFeverClient.bundledReports().map(ValleyFeverReport.init)
        let forecast = try XCTUnwrap(DiseaseForecaster.forecastValleyFever(reports))
        XCTAssertEqual(forecast.observedBars.count, 3)
        XCTAssertEqual(forecast.points.count, DiseaseForecaster.forecastMonths)
        XCTAssertEqual(forecast.anchorDate, SampleDay.parse("2026-10-31"))
        XCTAssertEqual(forecast.points.first?.monthLabel, "Nov 26")
        XCTAssertEqual(forecast.points.last?.monthLabel, "Apr 27")
        for point in forecast.points {
            XCTAssertTrue(point.predictedCases > 0)
            XCTAssertLessThanOrEqual(point.lowerCases, point.predictedCases)
            XCTAssertLessThanOrEqual(point.predictedCases, point.upperCases)
        }
        // Autumn peak (Nov) should exceed late-winter trough (Mar) per Kern seasonality.
        let nov = try XCTUnwrap(forecast.points.first { $0.monthLabel == "Nov 26" })
        let mar = try XCTUnwrap(forecast.points.first { $0.monthLabel == "Mar 27" })
        XCTAssertGreaterThan(nov.predictedCases, mar.predictedCases)
        XCTAssertGreaterThan(forecast.projectedSixMonthTotal, 0)
        XCTAssertLessThanOrEqual(forecast.projectedSixMonthLower, forecast.projectedSixMonthTotal)
        XCTAssertLessThanOrEqual(forecast.projectedSixMonthTotal, forecast.projectedSixMonthUpper)

        // Suppressed-only reports return nil cleanly.
        XCTAssertNil(DiseaseForecaster.forecastValleyFever([ValleyFeverReport(.init(cutoff: anchor, cases: nil))]))
    }

    func testForecastMethodologiesIncludeNamesDisclaimersAndOfficialHTTPSReferences() {
        let methods = [
            DiseaseForecaster.wastewaterMethodology,
            DiseaseForecaster.measlesMethodology,
            DiseaseForecaster.valleyFeverMethodology
        ]
        for method in methods {
            XCTAssertFalse(method.methodName.isEmpty)
            XCTAssertTrue(method.disclaimer.contains(method.methodName), "Disclaimer must name \(method.methodName)")
            XCTAssertGreaterThanOrEqual(method.references.count, 2)
            for ref in method.references {
                XCTAssertFalse(ref.title.isEmpty)
                XCTAssertEqual(ref.url.scheme, "https")
                XCTAssertNotNil(ref.url.host)
            }
        }
    }
}

// The fixture checks the outgoing Kern filter, advances pages, and returns the real portal schema.
private final class PortalStub: URLProtocol {
    private static let requests = OSAllocatedUnfairLock(initialState: [String: [URL]]())

    static func takeRequests(for suite: String) -> [URL] {
        requests.withLock { $0.removeValue(forKey: suite) ?? [] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let suite = request.value(forHTTPHeaderField: "X-Request-Log"), let url = request.url {
            Self.requests.withLock { $0[suite, default: []].append(url) }
        }
        if let url = request.url, let feed = CDCRegionalFeed.allCases.first(where: { $0.query == url }) {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let isNoro = feed == .norovirus
            let field = feed.isEnteric ? "percent_positive_3wma" : "percent_pos"
            let level = feed.isEnteric ? "WEST" : "Region 9"
            let target = feed.pathogen
            guard items.contains(URLQueryItem(name: "level", value: level)),
                  items.contains(URLQueryItem(name: "pathogen", value: target)),
                  items.contains(URLQueryItem(name: "$select", value: "mmwrweek_end,level,pathogen,\(field)")) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            if isNoro && request.value(forHTTPHeaderField: "X-Response-Mode") == "norovirusUnavailable" {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
            }
            respond([["mmwrweek_end": "2026-12-19", "pathogen": target, "level": level,
                      field: isNoro ? "7.21" : "12.34"]], url: url)
            return
        }
        if let url = request.url, url.host == CDCMeaslesClient.endpoint.host {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let filter = items?.first(where: { $0.name == "$where" })?.value ?? ""
            guard url.path == "/resource/akvg-8vrb.json", filter.contains("06029"),
                  filter.contains("mev_wt"), filter.contains("State_Territory") else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            if request.value(forHTTPHeaderField: "X-Response-Mode") == "cdcUnavailable" {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
            }
            respond([["sample_collect_date": "2024-03-01", "pcr_target_detect": "no"]], url: url)
            return
        }
        if let url = request.url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           items.contains(URLQueryItem(name: "resource_id", value: ValleyFeverClient.resourceID)) {
            guard items.contains(URLQueryItem(name: "filters", value: #"{"LOCATION":"KERN","METRIC_NAME":"N_CASES_PRELIMINARY"}"#)) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            func period(_ year: String, _ value: Any, annotation: Any = NSNull()) -> [String: Any] {
                ["DISEASE_NAME": "COCCIDIOIDOMYCOSIS", "LOCATION": "KERN", "LOCATION_LEVEL": "LHJ",
                 "METRIC_NAME": "N_CASES_PRELIMINARY", "DATE": "10/31/\(year)", "DATE_TYPE": "YTD",
                 "STRAT_ID": "YEAR", "STRAT_VALUE": year, "METRIC_VALUE": value, "DATA_ANNOTATION": annotation]
            }
            let total = request.value(forHTTPHeaderField: "X-Response-Mode") == "incompleteCasePage" ? 3 : 2
            respond(["success": true, "result": ["total": total,
                    "records": [period("2026", "17"), period("2025", NSNull(), annotation: "1")]]], url: url)
            return
        }
        guard let url = request.url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.contains(URLQueryItem(name: "filters", value: #"{"county_treatmentplant":"Kern"}"#)),
              items.contains(URLQueryItem(name: "resource_id", value: CDPHClient.resourceID)),
              let offset = items.first(where: { $0.name == "offset" })?.value.flatMap(Int.init) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
        }
        if offset > 0 && request.value(forHTTPHeaderField: "X-Response-Mode") == "fail" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
        }
        func row(_ id: Int, _ target: String, _ concentration: Any, county: String = "Kern") -> [String: Any] {
            ["_id": id, "pcr_target": target, "pcr_target_avg_conc": concentration,
             "county_treatmentplant": county, "sample_collect_date": "2024-03-01T00:00:00",
             "label_name": "Bakersfield", "pcr_target_units": "copies/L wastewater",
             "hum_frac_mic_conc": 1000, "hum_frac_mic_unit": "copies/L wastewater",
             "hum_frac_target_mic": "pepper mild mottle virus"]
        }
        let source = [row(1,"sars-cov-2",100), row(2,"sars-cov-2","300"), row(3,"flubv",20),
                      row(4,"fluav h5",96), row(5,"rsv",210,county: "Kings"),
                      row(6,"fluav",503).merging(["quality_flag": "yes"]) { _, rhs in rhs },
                      row(7,"measles virus",40), row(8," NoV GII ",60), row(9,"Rhinovirus",30),
                      row(10,"RV/EV",200), row(11,"nvo",90)]
        let page = Array(source.dropFirst(offset).prefix(2))
        let body: [String: Any] = ["success": true, "result": ["total": source.count, "records": page]]
        respond(body, url: url)
    }

    private func respond(_ body: Any, url: URL) {
        do {
            let data = try JSONSerialization.data(withJSONObject: body)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

extension BugChaserTests {
    func testYearComparisonWindowsAndWeights() throws {
        let end = SampleDay.parse("2024-02-29")!
        let prior = SampleDay.parse("2023-02-28")!
        let points = [
            DailyPoint(date: SampleDay.offset(-7, from: prior), value: 99),
            DailyPoint(date: prior, value: 0),
            DailyPoint(date: SampleDay.offset(-7, from: end), value: 99),
            DailyPoint(date: SampleDay.offset(-6, from: end), value: 2, sampleCount: 3),
            DailyPoint(date: end, value: 6)
        ]
        let comparison = try XCTUnwrap(YearComparison(points, measure: .concentration))
        XCTAssertEqual(comparison.recent.value, 3)
        XCTAssertEqual(comparison.prior?.date, prior)
        XCTAssertEqual(comparison.prior?.value, 0)
        XCTAssertEqual(comparison.difference, "Up from zero")
        XCTAssertNil(YearComparison([], measure: .detections))
        let gap = try XCTUnwrap(YearComparison([DailyPoint(date: end, value: 0)], measure: .detections))
        XCTAssertNil(gap.prior)
        XCTAssertEqual(gap.formatted(gap.recent), "0 of 1")
    }

    func testWeeklyAndSuppressedComparisons() throws {
        let points = [DailyPoint(date: SampleDay.offset(-364, from: anchor), value: 8),
                      DailyPoint(date: anchor, value: 12)]
        let weekly = try XCTUnwrap(YearComparison(points, measure: .positivity))
        XCTAssertEqual(weekly.prior?.value, 8)
        XCTAssertTrue(weekly.difference?.contains("percentage points") == true)
        let current = ValleyFeverReport(.init(cutoff: anchor, cases: 12))
        let previous = ValleyFeverReport(.init(cutoff: SampleDay.parse("2023-03-01")!, cases: nil))
        XCTAssertNil(YearComparison(current: current, reports: [previous])?.prior)
        XCTAssertNil(YearComparison(current: previous, reports: []))
    }

    func testReportAgeUsesObservationDay() {
        for limit in [14, 45] {
            XCTAssertFalse(ReportAge(SampleDay.offset(-limit, from: anchor), monthly: limit == 45, now: anchor).isOlder)
            XCTAssertTrue(ReportAge(SampleDay.offset(-limit - 1, from: anchor), monthly: limit == 45, now: anchor).isOlder)
        }
        XCTAssertEqual(ReportAge(nil).label, "No reports")
        XCTAssertEqual(ReportAge(anchor, now: anchor.addingTimeInterval(86399)).days, 0)
        XCTAssertEqual(ReportAge(anchor, now: SampleDay.offset(-1, from: anchor)).label, "Future date")
    }
}
