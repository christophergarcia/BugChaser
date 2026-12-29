import SwiftUI

struct DashboardOptions: View {
    let settings: DashboardSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Show all reports") { settings.hidden = [] }
                        .disabled(settings.hidden.isEmpty)
                        .accessibilityIdentifier("dashboard.restore")
                } footer: {
                    Text("Choose which reports appear on your dashboard and in its shared chart. Your watchlist, alerts, widgets and saved data stay the same.")
                }
                section("Kern wastewater", keys: [.covid19, .influenzaA, .influenzaB, .rsv, .norovirusGII, .rhinovirus],
                        note: "Norovirus GII and rhinovirus appear when local samples are available.")
                section("Local reports", keys: [.measles, .valleyFever])
                section("Regional labs", keys: CDCRegionalFeed.allCases.map(\.series))
            }
            .navigationTitle("Customize dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func section(_ title: String, keys: [ReportMix.Series], note: String? = nil) -> some View {
        Section {
            ForEach(keys) { key in
                Toggle(key.name, isOn: Binding(get: { settings.shows(key) }, set: { show in
                    if show { settings.hidden.remove(key) } else { settings.hidden.insert(key) }
                }))
                .accessibilityIdentifier("show.\(key.rawValue)")
            }
        } header: {
            Text(title)
        } footer: {
            if let note { Text(note) }
        }
    }
}
