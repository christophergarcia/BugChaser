import Foundation
import SwiftData
import SwiftUI

enum Pathogen: String, Codable, CaseIterable, Identifiable, Sendable {
    case measles, covid19, influenzaA, influenzaB, rsv

    var id: Self { self }

    var name: String {
        switch self {
        case .measles: "Measles"
        case .covid19: "COVID-19"
        case .influenzaA: "Influenza A"
        case .influenzaB: "Influenza B"
        case .rsv: "RSV"
        }
    }

    var symbol: String {
        switch self {
        case .measles: "circle.hexagongrid.fill"
        case .covid19: "microbe.fill"
        case .influenzaA: "allergens.fill"
        case .influenzaB: "aqi.medium"
        case .rsv: "lungs.fill"
        }
    }

    var accent: Color {
        switch self {
        case .measles: BugChaserPalette.adaptive(0x9D4569, 0xF4A3C4)
        case .covid19: BugChaserPalette.adaptive(0x24796C, 0x82D8C1)
        case .influenzaA: BugChaserPalette.adaptive(0xB15D36, 0xFFAC80)
        case .influenzaB: BugChaserPalette.adaptive(0x7C67A2, 0xC9ABF3)
        case .rsv: BugChaserPalette.adaptive(0x4478A5, 0x95C7EF)
        }
    }
}

enum ActivityLevel: String, CaseIterable {
    case low, moderate, high, veryHigh

    var title: String { self == .veryHigh ? "Very high" : rawValue.capitalized }

    var color: Color {
        switch self {
        case .low: BugChaserPalette.adaptive(0x256348, 0x8CE1AB)
        case .moderate: BugChaserPalette.adaptive(0x815709, 0xEAD084)
        case .high: BugChaserPalette.adaptive(0x9A481F, 0xFFB68F)
        case .veryHigh: BugChaserPalette.adaptive(0x9C354F, 0xFFACC1)
        }
    }
}

enum TrendDirection: String {
    case rising, steady, falling
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .rising: "arrow.up.right"
        case .steady: "arrow.right"
        case .falling: "arrow.down.right"
        }
    }
}

enum SampleDay {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    static func parse(_ text: String) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.map(\.count) == [4, 2, 2],
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              iso(date) == text else { return nil }
        return date
    }

    static func iso(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func label(_ date: Date, year: Bool = true) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt)
        if !year { style = Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day() }
        return date.formatted(style)
    }

    static func offset(_ days: Int, from date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date))!
    }
}

struct Sample: Decodable, Sendable {
    let pathogen: Pathogen
    let sampleDate: Date
    let normalizedConcentration: Double
    let sewershed: String
    let county: String
    let isExample: Bool

    var id: String { "\(pathogen.rawValue)_\(SampleDay.iso(sampleDate))_\(sewershed)" }

    init(pathogen: Pathogen, sampleDate: Date, normalizedConcentration: Double,
         sewershed: String, county: String = "Kern", isExample: Bool = false) {
        self.pathogen = pathogen
        self.sampleDate = SampleDay.calendar.startOfDay(for: sampleDate)
        self.normalizedConcentration = normalizedConcentration
        self.sewershed = sewershed
        self.county = county
        self.isExample = isExample
    }
}

@Model
final class SurveillanceRecord {
    @Attribute(.unique) var id: String
    var pathogenRaw: String
    var sampleDate: Date
    var normalizedConcentration: Double
    var sewershed: String
    var county: String = "Kern"
    var isExample: Bool = false

    var pathogen: Pathogen? { Pathogen(rawValue: pathogenRaw) }

    init(_ sample: Sample) {
        id = sample.id
        pathogenRaw = sample.pathogen.rawValue
        sampleDate = sample.sampleDate
        normalizedConcentration = sample.normalizedConcentration
        sewershed = sample.sewershed
        county = sample.county
        isExample = sample.isExample
    }
}
