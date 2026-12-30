import SwiftData
import SwiftUI
import UserNotifications

struct WatchlistView: View {
    @Bindable var list: Watchlist
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @Environment(\.modelContext) private var context
    @Environment(SurveillanceDataService.self) private var service
    @State private var readings: [ReportMix.Series: WatchReading] = [:]
    @State private var watchedOnly = false
    @State private var denied = false
    @State private var requesting = false
    @State private var requestFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Activity alerts", isOn: Binding(get: { list.enabled }, set: setAlerts))
                        .disabled(requesting || (list.watched.isEmpty && !list.enabled))
                    if denied {
                        Button("Allow notifications in Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                    if requestFailed || list.deliveryError {
                        Text("Notifications unavailable. Check your settings and try again.")
                    }
                    if list.enabled {
                        Toggle("Only unusually high readings", isOn: $list.radarOnly)
                        Toggle(list.radarOnly ? "Repeat while high" : "Repeat while rising", isOn: $list.repeatRises)
                    }
                } footer: {
                    if list.watched.isEmpty {
                        Text("Choose a disease below to enable alerts.")
                    } else if list.radarOnly {
                        Text("Outbreak Radar replaces rise alerts for watched diseases. Measles, Valley fever and reports without enough seasonal history won’t trigger alerts.")
                    } else {
                        Text("Alerts start with a new rise or detection. Turn on repeat for each new report that still meets the rule. Background checks depend on iOS.")
                    }
                }
                if !list.watched.isEmpty {
                    Picker("Show diseases", selection: $watchedOnly) {
                        Text("All diseases").tag(false)
                        Text("Watching (\(list.watched.count))").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                diseaseSection("Kern County", regional: false)
                diseaseSection("Regional labs", regional: true)
                if list.radarOnly && list.enabled {
                    Section("What triggers an alert?") {
                        Text("A new reading must exceed at least 90% of comparable weeks in prior seasons. Repeat sends each new qualifying report. iOS controls background checks.")
                    }
                } else {
                    Section("What triggers an alert?") {
                        Text("Wastewater averages rise more than 15% across consecutive 14-day periods, or increase from zero.")
                        Text("Measles is detected in wastewater, or preliminary Valley fever cases exceed last year’s total through the same date.")
                        Text("Lab positivity increases from the previous week. Western U.S. enteric results use a three-week average. HHS Region 9 respiratory results use weekly percentages.")
                    }
                }
            }
            .navigationTitle("Watchlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: phase) {
                guard phase == .active else { return }
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                denied = settings.authorizationStatus == .denied
            }
            .task(id: service.isRefreshing) {
                readings = (try? WatchReading.readings(in: context)) ?? [:]
            }
        }
    }

    @ViewBuilder
    private func diseaseSection(_ title: String, regional: Bool) -> some View {
        let keys = ReportMix.Series.allCases.filter {
            $0.isRegional == regional && (!watchedOnly || list.watched.contains($0))
        }
        if !keys.isEmpty {
            Section(title) {
                ForEach(keys) { row($0) }
            }
        }
    }

    private func row(_ key: ReportMix.Series) -> some View {
        Toggle(isOn: Binding(get: { list.watched.contains(key) }, set: { selected in
            if selected {
                list.watched.insert(key)
            } else {
                list.watched.remove(key)
                if list.watched.isEmpty { watchedOnly = false }
            }
        })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(key.name)
                if let feed = key.regionalFeed {
                    Text("\(feed.region) · \(feed.measure)").font(.caption).foregroundStyle(.secondary)
                }
                Text(status(key)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("watch.\(key.rawValue)")
    }

    private func status(_ key: ReportMix.Series) -> String {
        guard let reading = readings[key] else { return "No observed reports" }
        let label = reading.status(for: key)
        return "\(label) · \(SampleDay.iso(reading.date))"
    }

    private func setAlerts(_ enabled: Bool) {
        guard enabled else { list.enabled = false; return }
        requesting = true
        requestFailed = false
        Task {
            defer { requesting = false }
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                denied = !granted
                list.enabled = granted
            } catch { requestFailed = true }
        }
    }
}
