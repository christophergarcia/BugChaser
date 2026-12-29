import Foundation
import Observation

/// Store exclusions so newly supported reports are visible by default.
@MainActor @Observable
final class DashboardSettings {
    typealias Series = ReportMix.Series
    private let defaults: UserDefaults
    private static let key = "hiddenDashboardReports"
    var hidden: Set<Series> {
        didSet { defaults.set(hidden.map(\.rawValue).sorted(), forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        hidden = Set((defaults.stringArray(forKey: Self.key) ?? []).compactMap(Series.init))
    }

    func shows(_ series: Series) -> Bool { !hidden.contains(series) }

    func wastewater(in records: [SurveillanceRecord]) -> [Pathogen] {
        let optional: [Pathogen] = [Pathogen.norovirus, .rhinovirus].filter { pathogen in
            records.contains { $0.county == "Kern" && !$0.isExample && $0.pathogen == pathogen }
        }
        return ([Pathogen.covid19, .influenzaA, .influenzaB, .rsv] + optional).filter {
            shows($0.reportSeries)
        }
    }
}

extension Pathogen {
    var reportSeries: ReportMix.Series {
        switch self {
        case .covid19: .covid19
        case .influenzaA: .influenzaA
        case .influenzaB: .influenzaB
        case .rsv: .rsv
        case .norovirus: .norovirusGII
        case .rhinovirus: .rhinovirus
        case .measles: .measles
        }
    }
}

/// Approximate service-area centroids in CDPH's CA_all_sewersheds_centroids.csv.
/// The Kern portal rows associate BKERSFLD_P2 with East and BKERSFLD_P3 with West.
enum SamplingArea: String, CaseIterable, Identifiable {
    case east = "Kern (East Bakersfield)"
    case west = "Kern (West Bakersfield)"

    var id: Self { self }
    var name: String { self == .east ? "East Bakersfield" : "West Bakersfield" }
    var latitude: Double { self == .east ? 35.367269 : 35.329828 }
    var longitude: Double { self == .east ? -118.941496 : -119.114762 }

    init?(label: String) {
        switch label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "kern (east bakersfield)", "06029-001-01-00-00", "bkersfld_p2": self = .east
        case "kern (west bakersfield)", "06029-002-01-00-00", "bkersfld_p3": self = .west
        default: return nil
        }
    }

    func observations(in records: [SurveillanceRecord]) -> [PathogenSeries] {
        let samples = records.filter {
            !$0.isExample && $0.county == "Kern" && SamplingArea(label: $0.sewershed) == self
                && $0.normalizedConcentration.isFinite && $0.normalizedConcentration >= 0
        }
        return Pathogen.allCases.compactMap {
            let series = PathogenSeries($0, records: samples)
            return series.points.isEmpty ? nil : series
        }
    }
}
