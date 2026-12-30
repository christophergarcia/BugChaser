<h1 align="center">
  <img src="Website/assets/icon-256.png" width="80" alt=""><br>
  Bug Chaser
</h1>

<p align="center">Explore Kern County wastewater trends, measles detections, Valley fever reports and regional lab results on iPhone and iPad. Compare recent observations with local history and six-month forecasts.</p>

<p align="center">
  <a href="https://cmgarcia.com/bugchaser/">Product page</a> ·
  <a href="https://cmgarcia.com/bugchaser/#methodology">How to read the charts</a> ·
  <a href="https://cmgarcia.com/">Christopher Garcia</a>
</p>

<p align="center">
  <img src="Website/assets/dashboard_dark.png" width="29%" alt="Kern County dashboard with a pie chart of example reports by disease">
  &nbsp;
  <img src="Website/assets/influenza_detail.png" width="29%" alt="Influenza A sample history and shaded forecast interval">
  &nbsp;
  <img src="Website/assets/measles_detail.png" width="29%" alt="Measles wastewater testing days and estimated detection probability">
</p>

The screenshots and video tour use synthetic data to illustrate the controls. Check the sample and sync dates in the app for the latest reports.

## Explore Outbreak Radar

Tap **Outbreak Radar** on the dashboard. Filter by Kern wastewater or regional labs, then choose a disease and tap a bar to inspect a week. Diamonds mark seasonal medians. A seasonal flag describes observations and cannot confirm an outbreak or estimate individual risk. Regional lab percentages describe their published region.

Each series ends on its latest observed date. The chart compares each of 12 weeks with up to 27 historical weeks, within four weeks of the corresponding week 52, 104 and 156 weeks earlier. At least 12 historical weeks are required. Kern wastewater uses the mean of daily site averages with at least two sampled days per week. Lab results use published positivity. Missing weeks stay empty. Reports older than 14 days have no current flag. Examples, forecasts, future values, measles detections and cumulative Valley fever totals are excluded.

- **Unusually high** exceeds at least 90% of historical values. Ties do not count toward that percentage. **Sustained high** means two or more consecutive high weeks.
- **Accelerating** means two increases with a larger second increase and a value exceeding at least 75% of historical values, below the high threshold.
- **Easing** means a decline below the threshold after a high week.

In **Watchlist**, enable **Activity alerts** and **Only unusually high readings** to replace ordinary rise alerts with these high flags. This excludes unsupported diseases. The default alert rules are unchanged.

For an isolated Simulator demo, launch the installed app with `-BugChaserUITests -RadarPreview`. This uses synthetic curves and an in-memory store. Relaunch normally to view saved observations.

## Explore sampling areas

Choose **Site map** on the dashboard. Pan or zoom with Apple Maps, tap either pin, or use the East Bakersfield and West Bakersfield buttons. The viewfinder restores both pins. Each area shows its latest observed concentrations, sample dates and 90 days of readings ending on each virus’s last sample. The clock marks samples older than 14 days. A historical trend describes conditions at that time.

The pins use [CDPH’s published sewershed centers](https://github.com/calsuwers/public_dashboard_v2/blob/main/shape_file/CA_all_sewersheds_centroids.csv) for East Bakersfield (BKERSFLD_P2) and West Bakersfield (BKERSFLD_P3). They indicate approximate service areas. You can’t infer a collection address, service boundary or ZIP code from them. Countywide totals, examples and regional lab results stay off the map. The app never requests your location.

The first offline launch includes East Bakersfield samples. Refresh to load available West Bakersfield history. You can use the site buttons and saved readings offline even if map tiles are unavailable. **Filter dashboard chart to this site** applies the site to **Reports by disease**. Choose **Source → All sources** to clear it. Disease details remain countywide or regional.

## Customize the dashboard

Choose **Customize** to hide or show individual wastewater, local and regional reports. The app remembers these choices on this device. Report counts, dates, shares and chart exports reflect visible diseases. **Show all reports** restores the default. This preference leaves the map, comparison tool, saved records, sync, watchlist, alerts and widgets unchanged.

## Compare wastewater activity by area

Open COVID-19, influenza A or RSV and scroll to **Wastewater activity by area**. The solid line shows Kern County, the dashed line shows California and the dotted line shows the United States. Tap or drag to read all three values for a week. The history picker changes the period ending on the latest Kern reporting week.

Each line uses the weekly median of [CDC NWSS site activity levels](https://data.cdc.gov/d/atcp-73re) for reporting sites in that area. These are unweighted site summaries calculated for Bug Chaser. They use a different scale from the CDPH concentrations and forecasts above. Missing weeks break the line. Opening a supported detail loads saved or bundled readings and checks for updates once a day or after a new county sync.

## Compare trends

Tap **Compare trends** in **Reports by disease**. Pick two diseases with saved observations and choose 30 days, 90 days or one year. The period ends on the later of the two latest reports. Each chart has its own vertical scale and units. Compare timing across charts, since the same height can mean different values. Narrow displays and larger text sizes stack the charts.

Use **Seasonal overlay** to show the same period one, two or three years earlier. Solid green lines or circles show the selected period. Dashed blue lines or diamonds show the earlier one. Tap or drag either chart to inspect both at a shared position. Each reading shows its original UTC date. **Reset** returns to the latest reading in each period.

- Wastewater shows daily averages across observed Kern samples in copies per million PMMoV. Measles shows detection by tested day. Dates match by month and day, skipping February 29 when it has no counterpart.
- Valley fever shows preliminary year-to-date cases at published cutoffs. Month ends stay aligned across leap years.
- Regional positivity shifts by 52 weeks per year to preserve weekdays. A missing week breaks the line. Wastewater lines break after gaps longer than 14 days.

Only saved observations appear. Examples, forecasts and withheld counts are excluded. An empty period means the device has no matching readings. Some feeds have limited history.

## Add a trends widget

Open Bug Chaser once, then choose **Recent trends** in the Home Screen or Lock Screen widget gallery. The small, rectangular and inline layouts show one report. The medium Home Screen widget shows up to three. Tap a widget to open the watchlist.

Choose diseases with the dashboard star to limit the widget to your watchlist. An empty watchlist includes all observed series. Current rises and detections appear first, followed by other readings in date order. Older reports move to the end and lose their trend indicator after 14 days, or 45 days for Valley fever. The date is the observation date in UTC. Examples and forecasts stay out of widgets.

The app updates a local summary after refreshes and watchlist changes. WidgetKit controls when updates appear. The extension makes no network requests. By default the app and **BugChaserWidgets** share the App Group `group.org.kernwatch.WastewaterWatch`. For local iPhone builds with profiles that only support Keychain sharing, pass `CODE_SIGN_ENTITLEMENTS=App/LocalWidget.entitlements 'OTHER_SWIFT_FLAGS=$(inherited) -DLOCAL_WIDGET_KEYCHAIN'` to xcodebuild. The shared summary then stays in a device-only Keychain item that can persist after uninstall.

## Watch diseases and get alerts

Tap the star in the dashboard toolbar to choose diseases. The watchlist shows the latest observed date and trend for each series. Choices stay on this device. Turn on **Activity alerts** to request notification permission. With **Repeat while rising** off, a continuing rise stays quiet until the signal resets. Turn it on for each newer qualifying report.

- Kern wastewater uses the dashboard’s two sample-weighted 14-day windows. A rise means more than 15% growth or an increase from zero.
- Measles uses a positive wastewater testing day. Valley fever compares preliminary year-to-date cases with the same cutoff last year.
- Regional lab alerts compare positivity with exactly one week earlier, using three-week averages for Western U.S. enteric viruses and weekly positivity for HHS Region 9 respiratory viruses.

A refresh compares the newest saved readings before and after the update. Initial history, unchanged dates, examples, forecasts and future dates do not trigger alerts. Reports older than 14 days (45 for Valley fever) are excluded. Alerts describe published reports and do not estimate personal risk.

Bug Chaser requests another background check after six hours. iOS controls when checks run and can defer or skip them. Pull down to check immediately. Both manual and background refreshes use the same alert rules.

## Compare and share reports

Open a disease detail and scroll to **This time last year**. Wastewater concentrations use sample-weighted seven-day averages ending on the latest observation and the corresponding calendar date a year earlier. Measles compares detection days with tested days in those windows. A missing observation never counts as a negative test. Regional reports compare test positivity exactly 52 weeks apart, in percentage points. Valley fever compares preliminary totals through matching year-to-date cutoffs. A missing comparison means the saved data lacks that period.

In **Data & sync**, each clock shows the age of the newest observation in that feed, measured in UTC calendar days. The timestamp below the source is the last successful sync in local time. Amber highlights ages over 14 days for wastewater and lab data or 45 days for monthly Valley fever data. These are display thresholds chosen for the app. They do not establish a publication deadline.

Use the share icon on **Reports by disease** for the current filters or **Share report** in a detail for the selected history range. The dated image includes attribution and observed data only. Review it before using **Share image** to open the system share sheet. Rendering happens locally. Examples and forecasts stay out of exports.

## What the dashboard measures

**Reports by disease** shows how often each disease has data. Tap a slice or a disease name for its count, share and latest report date. Tap the selection again to clear it, or open the full chart from the details. VoiceOver users can adjust the chart or select a name.

Use **Source** to compare Kern County reports, regional lab results, wastewater or individual sampling sites such as East Bakersfield. The feeds do not identify ZIP codes. **Period** covers 30 days, 90 days, one year or all saved history, ending on the latest report for that source.

[The chart](Services/ReportMix.swift) counts one report per series per UTC day, including negative tests. It skips examples, forecasts and withheld counts. Reporting schedules vary, so a larger slice doesn’t imply more illness. With wastewater or a site selected, turn on **Detection days only** to count days with at least one positive measles test or a wastewater reading above zero. The date range stays fixed. Countywide measles tests have no site assignment.

In **Wastewater**, use the **90 days** menu to change how much wastewater history appears in the dashboard or preview six-month forecasts. The change column always compares two 14-day windows. Tap a row to inspect individual values, dates, units and methods. In wastewater and measles charts, turn the forecast off to see the selected history at full width.

| Reports | What to look for | Public source |
| --- | --- | --- |
| COVID-19, influenza A, influenza B, RSV | Viral copies per million copies of PMMoV, a wastewater marker used to compare samples | [California wastewater surveillance](https://data.ca.gov/%40california-department-of-public-health/cdph-wastewater-surveillance-data-california) |
| Measles | Days when participating sites tested wastewater and whether they detected measles | [CDC wastewater data for measles](https://data.cdc.gov/d/akvg-8vrb) |
| Valley fever | Preliminary year-to-date case counts compared with the same reporting cutoff last year | [California Valley fever dashboard](https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/ValleyFeverProvisionalDashboard.aspx) |
| Norovirus, rotavirus, enteric adenovirus | Three-week moving average of each virus’s test positivity in the Western U.S. | [CDC NREVSS enteric viruses](https://data.cdc.gov/d/yewv-3x24) |
| Rhinovirus / enterovirus, human metapneumovirus (HMPV), respiratory adenovirus | Weekly test positivity for each series in HHS Region 9, which includes California | [CDC NREVSS respiratory viruses](https://data.cdc.gov/d/rgnm-fkqb) |

**Regional lab trends** show the share of tests that were positive at participating labs. CDC combines rhinovirus and enterovirus, so the series cannot isolate rhinovirus. Respiratory and enteric adenovirus use separate tests and regions. The bundled CDC data ends December 12, 2026, with 209 weeks per series except rotavirus, which has 176. Each refresh requests the most recent 209 weeks per series to support seasonal comparisons. Each series saves independently. The app keeps these percentages separate from Kern County activity levels and forecasts. If CDPH publishes usable local wastewater readings for norovirus GII or rhinovirus, they appear under **Wastewater**.

**High and falling can both be true.** For wastewater concentrations, activity ranks the latest seven-day average against earlier weeks in Kern County. Direction compares the latest 14 days with the previous 14. A decrease greater than 15% earns a **Falling** label even when the current level is historically high. The app skips days without samples.

[Six-month forecasts](Services/DiseaseForecaster.swift) use damped trends for wastewater concentrations, a probability model for measles detections, and seasonal case patterns for Valley fever. Shading marks the model’s 80% uncertainty interval. These projections describe community data and cannot diagnose illness or estimate personal risk.

## Check how current the data is

On first launch the dashboard displays [bundled history](Resources/) while Bug Chaser automatically checks all nine feeds. It saves each successful update in SwiftData. If a source is unavailable, its saved reports remain visible and the app retries that source on the next launch. Once each source has synced, opening the app uses the saved data.

Open **Data & sync** to see when each feed last refreshed. Pull down on the dashboard or tap **Refresh Data** to check all nine feeds again. Check the sample date as well as the sync date. A successful refresh can still return older observations.

The app shows influenza B when measured observations are available. Upgrading removes earlier illustrative readings and keeps measured records.

## Run in Xcode

Open `Bug Chaser.xcodeproj`, select the **Bug Chaser** scheme, and choose an iPhone or iPad running iOS or iPadOS 17 or later. The project builds with Xcode 27.2. Press **⌘R** to run or **⌘U** for the [tests](Tests/BugChaserTests.swift). No account or API key is required.

```sh
xcodebuild -project "Bug Chaser.xcodeproj" -scheme "Bug Chaser" \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The app uses SwiftUI for the [dashboard](Views/DashboardView.swift), Swift Charts for [sample history](Views/PathogenDetailView.swift), and Metal for the [radar effect](Views/RadarSweep.metal). The [data service](Services/SurveillanceDataService.swift) filters California wastewater records to Kern County and combines samples by site and day.

## Run the checks

### Every build

The **BugChaserChecks** macOS target compiles the [regular unit tests](Tests/BugChaserTests.swift) with the app’s models and services. The linker applies an ad hoc signature to this local test tool so it can run as soon as linking finishes. A sandboxed phase runs those tests before every app build and stops on failure. Fixtures use bundled resources, stubbed responses and isolated storage. Run `Tests/prebuild.sh` for the same checks without building the app.

### Pushes

[GitHub Actions](.github/workflows/ios.yml) runs the push checks on every push and pull request. A local commit adds no test run.

Use a booted iPhone Simulator and the [browser test environment](Tests/check_web.py). Set `SIM_UDID` to the device identifier or omit the identifier when exactly one iPhone Simulator is booted.

```sh
Tests/verify.sh --push "$SIM_UDID" && python Tests/check_web.py --push
```

The push check runs the unit tests and [100,225 randomized cases](Tests/Host/FunctionalFuzz.swift) once on the host, then builds the app with the usual unit checks. The Simulator runs app-hosted tests and core [functional and accessibility tests](Tests/BugChaserUITests.swift) covering offline first-launch sync, report filtering, detail chart navigation, enlarged text and contrast. The browser exercises the product page in mobile light and desktop dark layouts and reports timings. Performance limits apply at release.

To replay the host checks alone, run `Tests/prebuild.sh 20261224` or supply another unsigned decimal seed. Supplying a seed compiles the additional fuzz harness. Each pass covers 2,500 UTC dates, 5,500 chart filters, sparkline positions and selections, 1,900 weighted summaries, 100 grouped series, 100 report and detection breakdowns by site and date, 100 first-launch and retry sequences, 90,000 report age and comparison checks, and 25 SwiftData updates including stale and empty snapshots.

The report preview UI test uses navigation seed 20261227. Each dashboard or detail preview must become available in under five seconds including XCTest overhead. Run it with `-only-testing:BugChaserUITests/BugChaserUITests/testReportPreviews` on the Bug Chaser scheme.

### Before release

```sh
Tests/verify.sh "$SIM_UDID" && python Tests/check_web.py
```

The release check includes the push suite, the Simulator performance budget test, validation of the new Xcode result bundle and local browser performance limits. Tested with Xcode 27 and Python 3.

The iPhone 17 Simulator workload uses 480 wastewater samples, 52 measles test days, 3 yearly Valley fever reports and 106 regional test results. The Simulator limits are 8 seconds to usable content, 2.5 seconds to select a disease in the legend and 9 seconds for the first and each repeated fast swipe pair, including XCTest waits. The 3,200-point-per-second swipe runs in both directions and checks that the footer and then the county heading are reachable in one gesture each. The check requires at least two measurements. Peak physical memory must stay at or below 84 MB and end-to-end scrolling plus deceleration at or below 1.35 seconds per swipe. These regression limits depend on the fixture and device. Screen-reader review and physical-device profiling remain separate.

Use **⌘U** on an iPhone Simulator to run the app-hosted tests and the [UI tests](Tests/BugChaserUITests.swift). The UI test launch argument `-BugChaserUITests` selects previously synced, synthetic in-memory reports and an offline URL session. Adding `-BugChaserFirstLaunch` starts without sync dates so startup and performance tests exercise automatic refresh while offline. The tests verify offline first-launch fallback, report selection, detail chart timeframes and scrubbing, wastewater source and detection filters, accessibility audits at standard and large text sizes, and release performance budgets.

### Product page

On a Mac with Google Chrome and a Python 3.12 virtual environment, follow the [browser test setup](Tests/check_web.py) and run `python Tests/check_web.py`. The checks serve `Website/` on loopback and exercise the video, appearance switch, tour, keyboard navigation, reduced motion and enlarged text in phone (light) and desktop (dark) layouts. The local limits are 2.5 seconds for startup, 32 MiB of sampled JavaScript heap and 500 ms for a scroll response. The browser measurements exclude native video memory. Use `--seed 20261224` to repeat the default navigation order.

## License

The [MIT License](LICENSE) permits free use, modification, and distribution, including in commercial products. Keep Christopher Garcia’s copyright notice and the MIT permission notice in all copies or substantial portions of the software.

Third-party data retains its original terms. The California Department of Public Health publishes [Cal-SuWers wastewater data](https://data.ca.gov/%40california-department-of-public-health/cdph-wastewater-surveillance-data-california) under Creative Commons Attribution (CC BY). The [bundled dataset](Resources/kern_wastewater_seed.json) uses PMMoV ratios by site and sample day.
