import SwiftData
import SwiftUI

struct ValleyFeverCard: View {
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var reports: [ValleyFeverReport]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(BugChaserPalette.pine)
                    .frame(width: 32, height: 32)
                    .background(BugChaserPalette.pine.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("Valley fever").font(.headline.bold())
                Spacer(minLength: 4)
                Text("Reported cases")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(BugChaserPalette.muted.opacity(0.12), in: Capsule())
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(BugChaserPalette.muted)
            }
            if let current = reports.first {
                if let count = current.cases {
                    Text("\(count) cases year to date")
                        .font(.subheadline.weight(.semibold))
                    Text("Preliminary through \(SampleDay.label(current.cutoff))")
                        .font(.caption).foregroundStyle(BugChaserPalette.muted)
                } else {
                    Text("Count unavailable through \(SampleDay.label(current.cutoff))").font(.subheadline)
                }
                if let prior = current.priorYear(in: reports), let count = prior.cases {
                    let year = String(SampleDay.calendar.component(.year, from: prior.cutoff))
                    Text("\(count) over the same period in \(year)")
                        .font(.caption).foregroundStyle(BugChaserPalette.muted)
                }
            } else {
                Text("No saved Kern County case reports").font(.subheadline).foregroundStyle(BugChaserPalette.muted)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BugChaserPanel())
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct ValleyFeverDetailView: View {
    @Query(sort: \ValleyFeverReport.cutoff, order: .reverse) private var reports: [ValleyFeverReport]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Valley fever").font(.largeTitle.bold())
                if let current = reports.first {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Kern County · Reported cases")
                            .foregroundStyle(BugChaserPalette.muted)
                        Text(current.cases?.formatted() ?? "Count unavailable")
                            .font(.largeTitle.bold().monospacedDigit())
                        Text("Preliminary year-to-date total through \(SampleDay.label(current.cutoff))")
                            .font(.subheadline)
                        if let prior = current.priorYear(in: reports),
                           let change = current.change(from: prior) {
                            let percent = abs(change).formatted(.percent.precision(.fractionLength(0...1)))
                            let year = String(SampleDay.calendar.component(.year, from: prior.cutoff))
                            Text(change == 0 ? "Same count as this period in \(year)." :
                                    "\(percent) \(change > 0 ? "higher" : "lower") than the same period in \(year).")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18).modifier(BugChaserPanel())
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Year-to-date totals").font(.headline)
                        ForEach(reports) { report in
                            LabeledContent("Through \(SampleDay.label(report.cutoff))",
                                           value: report.cases?.formatted() ?? "Unavailable")
                        }
                    }
                    .font(.subheadline).padding(18).modifier(BugChaserPanel())
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("About these reports").font(.headline)
                    Text("CDPH updates these cumulative counts monthly. They include confirmed, probable, and suspect cases of Valley fever among Kern County residents. Counts may change as reports are reviewed.")
                    Link("CDPH preliminary Valley fever data", destination: ValleyFeverClient.source)
                }
                .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).modifier(BugChaserPanel())
            }
            .padding(18).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(BugChaserPalette.canvas).foregroundStyle(BugChaserPalette.ink)
        .navigationTitle("Reported cases").navigationBarTitleDisplayMode(.inline)
    }
}
