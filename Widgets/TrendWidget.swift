import SwiftUI
import WidgetKit

private struct TrendsEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

private struct TrendsProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrendsEntry {
        TrendsEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (TrendsEntry) -> Void) {
        completion(TrendsEntry(date: .now, snapshot: WidgetSnapshot.sharedSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TrendsEntry>) -> Void) {
        let snapshot = WidgetSnapshot.sharedSnapshot()
        let now = Date.now
        // Age readings out even when the app does not wake up to fetch new reports.
        let changes = Set(snapshot?.items.map(\.expires) ?? []).filter { $0 > now }.sorted()
        let entries = ([now] + changes).map { TrendsEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3600))))
    }
}

private struct TrendView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: TrendsEntry

    private var accent: Color {
        scheme == .dark ? Color(red: 0.42, green: 0.85, blue: 0.75) : Color(red: 0, green: 0.42, blue: 0.34)
    }

    var body: some View {
        let items = entry.snapshot?.ordered(at: entry.date) ?? []
        let watching = entry.snapshot?.watching == true
        Group {
            if let first = items.first {
                switch family {
                case .accessoryInline:
                    Text(first.inlineLabel(at: entry.date))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityLabel("\(first.name), \(first.source), \(first.label(at: entry.date)), \(first.stamp(at: entry.date))")
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 1) {
                        name(first).font(.headline)
                        status(first)
                        Text("\(first.source) · \(first.stamp(at: entry.date))").font(.caption2)
                    }
                    .lineLimit(1).minimumScaleFactor(0.72)
                case .systemMedium where items.count > 1:
                    VStack(alignment: .leading, spacing: 0) {
                        if !typeSize.isAccessibilitySize { header(watching) }
                        ForEach(items.prefix(typeSize >= .xxLarge ? 2 : 3)) { item in
                            Spacer(minLength: 2)
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    name(item).font(.subheadline.bold())
                                    Text(item.source).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 0) {
                                    status(item)
                                    date(item)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.72)
                default:
                    VStack(alignment: .leading, spacing: 2) {
                        if !typeSize.isAccessibilitySize { header(watching) }
                        Spacer(minLength: 3)
                        name(first).font(.headline).lineLimit(2)
                        status(first)
                        Spacer(minLength: 3)
                        Text(first.source).font(.caption2).foregroundStyle(.secondary)
                        date(first)
                    }
                    .lineLimit(1).minimumScaleFactor(0.72)
                }
            } else if family == .accessoryInline {
                Text(watching ? "No watched reports" : "Open Bug Chaser")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Bug Chaser", systemImage: "scope").font(.headline)
                    Text(watching ? "No observed reports for watched diseases." : "Open the app to load reports.")
                        .font(.caption)
                }
            }
        }
        .dynamicTypeSize(...(family == .accessoryRectangular || family == .accessoryInline ? DynamicTypeSize.xLarge : .xxxLarge))
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive(watching)
        .widgetURL(WidgetSnapshot.link)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(uiColor: .systemBackground), accent.opacity(0.09)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
        }
    }

    private func name(_ item: WidgetSnapshot.Item) -> some View {
        Text(typeSize >= .xxLarge ? item.compactName : item.name)
            .accessibilityLabel(item.name)
    }

    private func header(_ watching: Bool) -> some View {
        Label(watching ? "Watching" : "Bug Chaser", systemImage: watching ? "star.fill" : "scope")
            .font(.caption.bold()).foregroundStyle(accent).widgetAccentable()
    }

    private func status(_ item: WidgetSnapshot.Item) -> some View {
        let stale = item.expires <= entry.date
        return HStack(spacing: 3) {
            Image(systemName: stale ? "clock" : item.symbol).accessibilityHidden(true)
            Text(item.label(at: entry.date))
        }
        .font(.caption.bold())
        .foregroundStyle(family == .accessoryRectangular || stale ? Color.primary : accent)
        .widgetAccentable()
    }

    private func date(_ item: WidgetSnapshot.Item) -> some View {
        Text(item.stamp(at: entry.date)).font(.caption2).foregroundStyle(.secondary)
    }
}

@main
struct TrendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: TrendsProvider()) { entry in
            TrendView(entry: entry)
        }
        .configurationDisplayName("Recent trends")
        .description("See observed trends from your watchlist or the latest available reports.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
