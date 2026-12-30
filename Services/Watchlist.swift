import Foundation
import SwiftData
#if os(iOS)
import UserNotifications
#endif

struct WatchReading {
    typealias Series = ReportMix.Series
    let date: Date
    let rising: Bool?
    let detail: String

    var direction: TrendDirection? = nil

    func status(for key: Series) -> String {
        if let direction { return direction.title }
        return switch (key, rising) {
        case (_, nil): "No comparison"
        case (.measles, true): "Detected"
        case (.measles, false): "Not detected"
        case (.valleyFever, true): "Above last year"
        case (.valleyFever, false): "At or below last year"
        case (_, true): "Rising"
        case (_, false): "Not rising"
        }
    }

    func symbol(for key: Series) -> String {
        if let direction { return direction.symbol }
        if key == .measles { return rising == true ? "waveform.badge.plus" : "waveform" }
        guard let rising else { return "minus" }
        return rising ? "arrow.up.right" : "lessthanorequal"
    }

    static func readings(in context: ModelContext) throws -> [Series: WatchReading] {
        var result = [Series: WatchReading]()
        let records = try context.fetch(FetchDescriptor<SurveillanceRecord>()).filter { !$0.isExample }
        for pathogen in Pathogen.allCases where pathogen != .measles {
            let data = PathogenSeries(pathogen, records: records)
            guard let end = data.points.last?.date else { continue }
            let key = pathogen.reportSeries
            result[key] = Self(date: end, rising: data.summary.direction.map { $0 == .rising },
                               detail: "Kern wastewater rose over the previous 14-day period.",
                               direction: data.summary.direction)
        }
        let days = try context.fetch(FetchDescriptor<MeaslesDay>())
        if let latest = days.max(by: { $0.date < $1.date }) {
            result[.measles] = Self(date: latest.date, rising: latest.detected,
                                    detail: "Measles was detected in Kern wastewater.")
        }
        let reports = try context.fetch(FetchDescriptor<ValleyFeverReport>())
        if let latest = reports.max(by: { $0.cutoff < $1.cutoff }) {
            let higher = latest.cases.flatMap { total in
                latest.priorYear(in: reports)?.cases.map { total > $0 }
            }
            result[.valleyFever] = Self(date: latest.cutoff, rising: higher,
                                       detail: "Preliminary Kern cases exceed last year’s total through the same date.")
        }
        let weeks = try context.fetch(FetchDescriptor<RegionalWeek>())
        for feed in CDCRegionalFeed.allCases {
            let rows = weeks.filter { $0.dataset == feed.rawValue }
            guard let latest = rows.max(by: { $0.date < $1.date }) else { continue }
            let prior = rows.first { $0.date == SampleDay.offset(-7, from: latest.date) }
            let key = feed.series
            result[key] = Self(date: latest.date, rising: prior.map { latest.percent > $0.percent },
                               detail: "\(feed.region) lab positivity rose from the previous week.",
                               direction: prior.map { latest.percent == $0.percent ? .steady :
                                   (latest.percent > $0.percent ? .rising : .falling) })
        }
        return result
    }

    func qualifies(for series: Series, after previous: Self?, repeatRises: Bool, now: Date) -> Bool {
        let age = ReportAge(date, monthly: series == .valleyFever, now: now)
        guard rising == true, !age.isOlder, let days = age.days, days >= 0,
              let previous, date > previous.date else { return false }
        return repeatRises || previous.rising != true
    }
}

@MainActor @Observable
final class Watchlist {
    typealias Series = ReportMix.Series
    private let defaults: UserDefaults
    var watched: Set<Series> {
        didSet { defaults.set(watched.map(\.rawValue), forKey: "watchedSeries") }
    }
    var enabled: Bool {
        didSet { defaults.set(enabled, forKey: "activityAlerts") }
    }
    var repeatRises: Bool {
        didSet { defaults.set(repeatRises, forKey: "repeatRises") }
    }
    var radarOnly: Bool {
        didSet { defaults.set(radarOnly, forKey: "radarOnly") }
    }
    var deliveryError = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
        watched = Set((defaults.stringArray(forKey: "watchedSeries") ?? []).compactMap(Series.init))
        radarOnly = defaults.bool(forKey: "radarOnly")
        enabled = defaults.bool(forKey: "activityAlerts")
        repeatRises = defaults.bool(forKey: "repeatRises")
    }

    private func alertReadings(in context: ModelContext, now: Date) throws -> [Series: WatchReading] {
        guard radarOnly else { return try WatchReading.readings(in: context) }
        let history = try ComparisonHistory(context: context, now: now)
        let scans = OutbreakRadar.scan(history.values.filter { watched.contains($0.key) }, now: now)
        return Dictionary(uniqueKeysWithValues: scans.compactMap { scan in
            guard scan.latest.rank != nil else { return nil }
            let reading = WatchReading(date: scan.latest.date, rising: scan.latest.high,
                detail: "\(scan.source) exceeded at least 90% of comparable weeks in prior seasons.")
            return (scan.id, reading)
        })
    }

    func baseline(in context: ModelContext, now: Date = .now) -> [Series: WatchReading]? {
        guard enabled, !watched.isEmpty else { return nil }
        return try? alertReadings(in: context, now: now).filter { watched.contains($0.key) }
    }

    func changes(since before: [Series: WatchReading], in context: ModelContext, now: Date) throws -> [(Series, WatchReading)] {
        guard enabled else { return [] }
        let latest = try alertReadings(in: context, now: now)
        return Series.allCases.compactMap { key in
            guard watched.contains(key), let reading = latest[key],
                  reading.qualifies(for: key, after: before[key], repeatRises: repeatRises, now: now)
            else { return nil }
            return (key, reading)
        }
    }

    #if os(iOS)
    func notify(since before: [Series: WatchReading], in context: ModelContext) async {
        do {
            let alerts = try changes(since: before, in: context, now: .now)
            guard !alerts.isEmpty else { return }
            deliveryError = false
            for (key, reading) in alerts {
                guard enabled, !Task.isCancelled else { return }
                guard watched.contains(key) else { continue }
                let content = UNMutableNotificationContent()
                content.title = key.name
                content.body = "\(reading.detail) Report date: \(SampleDay.iso(reading.date))."
                content.sound = .default
                let id = "\(key.rawValue)-\(SampleDay.iso(reading.date))"
                do {
                    try await UNUserNotificationCenter.current().add(.init(identifier: id, content: content, trigger: nil))
                } catch { deliveryError = true }
            }
        } catch { deliveryError = true }
    }
    #endif
}
