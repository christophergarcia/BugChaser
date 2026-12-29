import Foundation
#if os(iOS) && LOCAL_WIDGET_KEYCHAIN
import Security
#endif

/// Only observed public summaries cross the app/extension boundary.
struct WidgetSnapshot: Codable, Equatable {
    static let kind = "BugChaserTrends"
    static let link = URL(string: "bugchaser://watchlist")!
    static var location: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.org.kernwatch.WastewaterWatch")?
            .appendingPathComponent("trends-v1.json")
        #else
        nil
        #endif
    }

    #if os(iOS)
    // Local provisioning profiles can share a keychain item without an App Group.
    #if LOCAL_WIDGET_KEYCHAIN
    private static var query: [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "WidgetSummaryGroup") as? String else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccessGroup as String: group,
                kSecAttrService as String: kind,
                kSecAttrAccount as String: "trends-v1"]
    }
    #endif

    static func sharedSnapshot() -> Self? {
        #if LOCAL_WIDGET_KEYCHAIN
        guard var request = query else { return nil }
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
        #else
        return read(from: location)
        #endif
    }

    private func saveShared() throws -> Bool {
        #if LOCAL_WIDGET_KEYCHAIN
        guard let query = Self.query, Self.sharedSnapshot() != self else { return false }
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(self),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let item = query.merging(values) { _, new in new }
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
        #else
        guard let url = Self.location else { return false }
        return try save(to: url)
        #endif
    }
    #endif

    struct Item: Codable, Identifiable, Equatable {
        let id: String
        let name: String
        let source: String
        let date: Date
        let expires: Date
        let status: String
        let symbol: String
        let highlighted: Bool

        func label(at now: Date) -> String {
            now >= expires ? "Older report" : status
        }

        var compactName: String {
            switch id {
            case "rhinovirusEnterovirus": "Rhino/entero"
            case "respiratoryAdenovirus": "Resp. adeno"
            case "entericAdenovirus": "Enteric adeno"
            case "influenzaA": "Flu A"
            case "influenzaB": "Flu B"
            default: name
            }
        }

        func inlineLabel(at now: Date) -> String {
            if now >= expires { return "\(compactName) · Older report" }
            if id == "valleyFever" {
                if highlighted { return "Valley fever > last year" }
                if symbol == "lessthanorequal" { return "Valley fever ≤ last year" }
            }
            let trend: String = switch symbol {
            case "arrow.up.right": "↗"
            case "arrow.down.right": "↘"
            case "arrow.right": "→"
            default: status
            }
            return "\(compactName) \(trend) · \(stamp(at: now))"
        }

        func stamp(at now: Date) -> String {
            var style = Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()
            if now >= expires { style = style.year(.twoDigits) }
            return date.formatted(style)
        }
    }

    let watching: Bool
    let items: [Item]

    func ordered(at now: Date) -> [Item] {
        items.filter { $0.date <= now }.sorted { a, b in
            if (a.expires > now) != (b.expires > now) { return a.expires > now }
            if a.expires > now && a.highlighted != b.highlighted { return a.highlighted }
            if a.date != b.date { return a.date > b.date }
            return a.id < b.id
        }
    }

    static func read(from url: URL?) -> Self? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save(to url: URL) throws -> Bool {
        guard Self.read(from: url) != self else { return false }
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        return true
    }
}

#if !WIDGET_EXTENSION
import SwiftData
#if os(iOS)
import WidgetKit
#endif

extension WidgetSnapshot {
    init(readings: [ReportMix.Series: WatchReading], watched: Set<ReportMix.Series>, now: Date) {
        watching = !watched.isEmpty
        items = ReportMix.Series.allCases.compactMap { key in
            guard watched.isEmpty || watched.contains(key), let reading = readings[key],
                  reading.date <= now else { return nil }
            let source = key.regionalFeed?.region ?? (key == .valleyFever ? "Kern cases" : "Kern wastewater")
            let limit = ReportAge.limit(monthly: key == .valleyFever)
            return Item(id: key.rawValue, name: key.name, source: source, date: reading.date,
                        expires: SampleDay.offset(limit + 1, from: reading.date),
                        status: reading.status(for: key), symbol: reading.symbol(for: key),
                        highlighted: reading.rising == true)
        }
    }

    #if os(iOS)
    @MainActor
    static func publish(from context: ModelContext, watched: Set<ReportMix.Series>) {
        guard let readings = try? WatchReading.readings(in: context) else { return }
        let snapshot = Self(readings: readings, watched: watched, now: .now)
        if (try? snapshot.saveShared()) == true {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }
    #endif
}
#endif
