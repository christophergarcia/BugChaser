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

## What the dashboard measures

**Reports by disease** shows how often each disease has data. Tap a slice or a disease name for its count, share and latest report date. Tap the selection again to clear it, or open the full chart from the details. VoiceOver users can adjust the chart or select a name.

Use **Source** to compare Kern County reports, regional lab results, wastewater or individual sampling sites such as East Bakersfield. The feeds do not identify ZIP codes. **Period** covers 30 days, 90 days, one year or all saved history, ending on the latest report for that source.

[The chart](Services/ReportMix.swift) counts one report per series per UTC day, including negative tests. It skips examples, forecasts and withheld counts. Reporting schedules vary, so a larger slice doesn’t imply more illness. With wastewater or a site selected, turn on **Detection days only** to count days with at least one positive measles test or a wastewater reading above zero. The date range stays fixed. Countywide measles tests have no site assignment.

In **Wastewater**, use the **90 days** menu to change how much wastewater history appears in the dashboard or preview six-month forecasts. The change column always compares two 14-day windows. Tap a row to inspect individual values, dates, units and methods. In wastewater and measles charts, turn the forecast off to see the selected history at full width.

| Reports | What to look for | Public source |
| --- | --- | --- |
| COVID-19, influenza A, influenza B, RSV | Viral copies per million copies of PMMoV, a wastewater marker used to compare samples | [California wastewater surveillance](https://data.chhs.ca.gov/dataset/cdph-wastewater-surveillance-data-california) |
| Measles | Days when participating sites tested wastewater and whether they detected measles | [CDC wastewater data for measles](https://data.cdc.gov/d/akvg-8vrb) |
| Valley fever | Preliminary year-to-date case counts compared with the same reporting cutoff last year | [California Valley fever dashboard](https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/ValleyFeverProvisionalDashboard.aspx) |
| Norovirus | Three-week moving average of positive lab test percentages in the Western U.S. | [CDC NREVSS enteric viruses](https://data.cdc.gov/d/yewv-3x24) |
| Rhinovirus / enterovirus | Weekly percentage of tests positive for either virus in HHS Region 9, which includes California | [CDC NREVSS respiratory viruses](https://data.cdc.gov/d/rgnm-fkqb) |

**Regional lab trends** show the share of tests that were positive at participating labs. CDC combines rhinovirus and enterovirus, so the series cannot isolate rhinovirus. Each feed includes 53 weeks of bundled reports and refreshes independently. The app keeps these percentages separate from Kern County activity levels and forecasts. If CDPH publishes usable local wastewater readings for norovirus GII or rhinovirus, they appear under **Wastewater**.

**High and falling can both be true.** For wastewater concentrations, activity ranks the latest seven-day average against earlier weeks in Kern County. Direction compares the latest 14 days with the previous 14. A decrease greater than 15% earns a **Falling** label even when the current level is historically high. The app skips days without samples.

[Six-month forecasts](Services/DiseaseForecaster.swift) use damped trends for wastewater concentrations, a probability model for measles detections, and seasonal case patterns for Valley fever. Shading marks the model’s 80% uncertainty interval. These projections describe community data and cannot diagnose illness or estimate personal risk.

## Check how current the data is

On first launch the dashboard displays [bundled history](Resources/) while Bug Chaser automatically checks all five public feeds. It saves each successful update in SwiftData. If a source is unavailable, its saved reports remain visible and the app retries that source on the next launch. Once each source has synced, opening the app uses the saved data.

Open **Data & sync** to see when each feed last refreshed. Pull down on the dashboard or tap **Refresh Data** to check all five sources again. Check the sample date as well as the sync date. A successful refresh can still return older observations.

An **Example** label means a chart uses illustrative data because the local feed has no usable observations for that virus. [TrendAnalyzer](Services/TrendAnalyzer.swift) switches to measured data when it becomes available.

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

The push check runs the unit tests and [102,100 randomized cases](Tests/Host/FunctionalFuzz.swift) once on the host, then builds the app with the usual unit checks. The Simulator runs app-hosted tests and [functional and accessibility tests](Tests/BugChaserUITests.swift) including fast swipes, chart navigation, enlarged text, contrast and offline recovery. The browser exercises the product page and reports timings. Performance limits apply at release.

To replay the host checks alone, run `Tests/prebuild.sh 20261224` or supply another unsigned decimal seed. Supplying a seed compiles the additional fuzz harness. Each pass covers 25,000 UTC dates, 55,000 chart filters, sparkline positions and selections, 19,000 weighted summaries, 1,000 grouped series, 1,000 report and detection breakdowns by site and date, 1,000 first-launch and retry sequences, and 100 SwiftData updates including stale and empty snapshots.

### Before release

```sh
Tests/verify.sh "$SIM_UDID" && python Tests/check_web.py
```

The release check includes the push suite, both Simulator performance tests, validation of the new Xcode result bundle and local browser performance limits. Tested with Xcode 27 and Python 3.

The iPhone 17 Simulator workload uses 480 wastewater samples, 52 measles test days, 3 yearly Valley fever reports and 106 regional test results. The Simulator limits are 8 seconds to usable content, 2.5 seconds to select a disease in the legend and 9 seconds for the first and each repeated fast swipe pair, including XCTest waits. Both the standard fast swipe and a 3,200-point-per-second swipe run in both directions. The latter checks that the footer and then the county heading are reachable in one gesture each. This keeps the end-to-end measurement comparable when a longer dashboard allows a standard swipe to coast to a stop before reaching the edge. The check requires at least two measurements. Peak physical memory must stay at or below 84 MB and end-to-end scrolling plus deceleration at or below 1.35 seconds per swipe. These regression limits depend on the fixture and device. Screen-reader review and physical-device profiling remain separate.

Use **⌘U** on an iPhone Simulator to run the app-hosted tests and the [UI tests](Tests/BugChaserUITests.swift). The UI test launch argument `-BugChaserUITests` selects previously synced, synthetic in-memory reports and an offline URL session. Adding `-BugChaserFirstLaunch` starts without sync dates so the startup and performance tests exercise automatic refresh while offline. The tests measure repeated fast dashboard scrolling, randomize report order, dashboard previews, chart ranges and drag positions (seed `20261224`), and check recovery after a failed refresh. They check pie selection, filter totals and wastewater detections, audit the dashboard and an influenza detail screen, confirm that preview settings survive back navigation, and verify that relaunch restores the default 90-day view. For an optimized scrolling comparison run the following with the same iPhone Simulator before and after the change.

```sh
xcodebuild -project "Bug Chaser.xcodeproj" -scheme "Bug Chaser" -configuration Release \
  -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO \
  ENABLE_TESTABILITY=YES -only-testing:BugChaserUITests/BugChaserUITests/testDashboardScrolling test
```

### Product page

On a Mac with Google Chrome and a Python 3.12 virtual environment, follow the [browser test setup](Tests/check_web.py) and run `python Tests/check_web.py`. The checks serve `Website/` on loopback and exercise the video, appearance switch, tour, keyboard navigation, reduced motion and enlarged text in phone and desktop layouts. The local limits are 2.5 seconds for startup, 32 MiB of sampled JavaScript heap and 500 ms for a scroll response. The browser measurements exclude native video memory. Use `--seed 20261224` to repeat the default navigation order.

## License

The [MIT License](LICENSE) permits free use, modification, and distribution, including in commercial products. Keep Christopher Garcia’s copyright notice and the MIT permission notice in all copies or substantial portions of the software.

Third-party data retains its original terms. The California Department of Public Health publishes [Cal-SuWers wastewater data](https://data.ca.gov/%40california-department-of-public-health/cdph-wastewater-surveillance-data-california) under Creative Commons Attribution (CC BY). The [bundled dataset](Resources/kern_wastewater_seed.json) uses PMMoV ratios by site and sample day and includes an illustrative influenza B series.
