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
  <img src="Website/assets/dashboard_dark.png" width="29%" alt="Kern County dashboard with the latest sample date and local health indicators">
  &nbsp;
  <img src="Website/assets/influenza_detail.png" width="29%" alt="Influenza A sample history and shaded forecast interval">
  &nbsp;
  <img src="Website/assets/measles_detail.png" width="29%" alt="Measles wastewater testing days and estimated detection probability">
</p>

## What the dashboard measures

Open a card to inspect the dates, units, and method behind its chart. Wastewater and regional lab charts offer 30 days, 90 days, and one year of history.

| Cards | What to look for | Public source |
| --- | --- | --- |
| COVID-19, influenza A, influenza B, RSV | Viral copies per million copies of PMMoV, a wastewater marker used to compare samples | [California wastewater surveillance](https://data.chhs.ca.gov/dataset/cdph-wastewater-surveillance-data-california) |
| Measles | Days when participating sites tested wastewater and whether they detected measles | [CDC wastewater data for measles](https://data.cdc.gov/d/akvg-8vrb) |
| Valley fever | Preliminary year-to-date case counts compared with the same reporting cutoff last year | [California Valley fever dashboard](https://www.cdph.ca.gov/Programs/CID/DCDC/Pages/ValleyFeverProvisionalDashboard.aspx) |
| Norovirus | Three-week moving average of positive lab test percentages in the Western U.S. | [CDC NREVSS enteric viruses](https://data.cdc.gov/d/yewv-3x24) |
| Rhinovirus / enterovirus | Weekly percentage of tests positive for either virus in HHS Region 9, which includes California | [CDC NREVSS respiratory viruses](https://data.cdc.gov/d/rgnm-fkqb) |

**Regional lab trends** show the share of tests that were positive at participating labs. CDC combines rhinovirus and enterovirus, so the series cannot isolate rhinovirus. Each feed includes 53 weeks of bundled reports and refreshes independently. The app keeps these percentages separate from Kern County activity levels and forecasts. If CDPH publishes usable local wastewater readings for norovirus GII or rhinovirus, they appear under local surveillance.

**High and falling can both be true.** For wastewater concentrations, activity ranks the latest seven-day average against earlier weeks in Kern County. Direction compares the latest 14 days with the previous 14. A decrease greater than 15% earns a **Falling** label even when the current level is historically high. The app skips days without samples.

[Six-month forecasts](Services/DiseaseForecaster.swift) use damped trends for wastewater concentrations, a probability model for measles detections, and seasonal case patterns for Valley fever. Shading marks the model’s 80% uncertainty interval. These projections describe community data and cannot diagnose illness or estimate personal risk.

## Check how current the data is

The app ships with [bundled history](Resources/) and keeps a local SwiftData cache. Open **Data & sync** to see when each feed last refreshed, or pull down on the dashboard to request new records. Check the sample date as well as the sync date. A successful refresh can still return older observations.

An **Example** label means a chart uses illustrative data because the local feed has no usable observations for that virus. [TrendAnalyzer](Services/TrendAnalyzer.swift) switches to measured data when it becomes available.

## Run in Xcode

Open `Bug Chaser.xcodeproj`, select the **Bug Chaser** scheme, and choose an iPhone or iPad running iOS or iPadOS 17 or later. The project builds with Xcode 27.2. Press **⌘R** to run or **⌘U** for the [tests](Tests/BugChaserTests.swift). No account or API key is required.

```sh
xcodebuild -project "Bug Chaser.xcodeproj" -scheme "Bug Chaser" \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The app uses SwiftUI for the [dashboard](Views/DashboardView.swift), Swift Charts for [sample history](Views/PathogenDetailView.swift), and Metal for the [radar effect](Views/RadarSweep.metal). The [data service](Services/SurveillanceDataService.swift) filters California wastewater records to Kern County and combines samples by site and day.

## License

The [MIT License](LICENSE) permits free use, modification, and distribution, including in commercial products. Keep Christopher Garcia’s copyright notice and the MIT permission notice in all copies or substantial portions of the software.

Third-party data retains its original terms. The California Department of Public Health publishes [Cal-SuWers wastewater data](https://data.ca.gov/%40california-department-of-public-health/cdph-wastewater-surveillance-data-california) under Creative Commons Attribution (CC BY). The [bundled dataset](Resources/kern_wastewater_seed.json) uses PMMoV ratios by site and sample day and includes an illustrative influenza B series.
