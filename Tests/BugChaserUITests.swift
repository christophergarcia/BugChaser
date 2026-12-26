import UIKit
import XCTest

final class BugChaserUITests: XCTestCase {

    @MainActor
    private func reviewApp(largeText: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments.append("-BugChaserUITests")
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        }
        return app
    }

    @MainActor
    private func revealBelow(_ target: XCUIElement, in app: XCUIApplication) {
        // The card stacks its controls and legend at accessibility text sizes.
        for _ in 0..<6 {
            if target.exists && target.isHittable { return }
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(target.isHittable, "Could not reach \(target.identifier)")
    }

    @MainActor
    private func expectReports(_ count: Int, on chart: XCUIElement, context: String = "") {
        // Filtering can finish after the menu closes. Match the entire count, including the unit.
        let expected = NSPredicate(format: "value MATCHES %@", ".*\\b\(count) reports\\b.*")
        let ready = XCTNSPredicateExpectation(predicate: expected, object: chart)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 4), .completed,
                       "Expected \(count) reports. \(context), value=\(String(describing: chart.value))")
    }

    @MainActor
    private func assertDashboardHeader(in app: XCUIApplication) {
        let name = app.staticTexts["dashboard.appName"]
        let county = app.staticTexts["dashboard.county"]
        XCTAssertEqual(name.label, "Bug Chaser")
        XCTAssertEqual(county.label, "Kern County")
        let left = name.frame, right = county.frame
        XCTAssertFalse(left.isEmpty || right.isEmpty)
        XCTAssertTrue(app.frame.contains(left.union(right)))
        XCTAssertLessThanOrEqual(left.maxX, right.minX)
        XCTAssertEqual(left.midY, right.midY, accuracy: 4, "App and county should share one line")
    }

    @MainActor
    func testFirstLaunchAutomaticallyChecksSourcesAndKeepsOfflineCharts() throws {
        let app = reviewApp()
        app.launchArguments.append("-BugChaserFirstLaunch")
        app.launch()

        // The offline session must report an attempted sync before any refresh gesture.
        let status = app.staticTexts["dashboard.refreshFailed"]
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertTrue(status.label.contains("Showing saved data"))
        let chart = app.descendants(matching: .any)["mix.chart"]
        expectReports(310, on: chart)
        try app.performAccessibilityAudit(for: [.textClipped, .contrast, .sufficientElementDescription])
        app.buttons["Data and sync information"].tap()
        let error = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn’t refresh")).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        for name in ["CDPH wastewater", "CDC measles", "CDPH Valley fever", "CDC norovirus", "CDC rhinovirus"] {
            XCTAssertTrue(error.label.contains(name), "Missing first-launch request for \(name)")
        }
        XCTAssertTrue(app.buttons["Refresh Data"].isEnabled)
        app.buttons["Done"].tap()
        let covid = app.buttons["mix.legend.covid19"]
        covid.tap()
        XCTAssertTrue(covid.isSelected)
    }

    @MainActor
    func testAccessibility() throws {
        let app = reviewApp()
        app.launch()
        let chart = app.descendants(matching: .any)["mix.chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        assertDashboardHeader(in: app)
        XCTAssertEqual(chart.label, "Reports by disease")
        expectReports(310, on: chart)
        XCTAssertEqual(app.buttons["mix.source"].label, "Report source")
        XCTAssertEqual(app.buttons["mix.period"].label, "Report period")
        let covid = app.buttons["mix.legend.covid19"]
        XCTAssertTrue(covid.label.contains("COVID-19"))
        XCTAssertTrue((covid.value as? String)?.contains("90 reports") == true)
        XCTAssertTrue((app.buttons["mix.legend.influenzaB"].value as? String)?.contains("Example") == true)
        XCTAssertFalse(covid.isSelected)
        // Audit the control tree. Verify actual scaled geometry in a second launch below.
        try app.performAccessibilityAudit(for: [.elementDetection, .hitRegion, .sufficientElementDescription, .trait, .contrast])
        covid.tap()
        XCTAssertTrue(covid.isSelected)
        XCTAssertTrue(app.buttons["mix.detail"].waitForExistence(timeout: 4))
        capture("dashboard-selected")
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .trait, .hitRegion, .contrast])
        XCTAssertTrue(covid.isSelected, "Changing Dynamic Type must preserve the selected slice")
        covid.tap()
        XCTAssertFalse(covid.isSelected)
        XCTAssertEqual(app.buttons["dashboard.preview"].value as? String, "90 days")
    }

    @MainActor
    func testAccessibilityLargeText() throws {
        let normal = reviewApp()
        normal.launch()
        XCTAssertTrue(normal.buttons["mix.source"].waitForExistence(timeout: 8))
        let original = normal.staticTexts["dashboard.sampleDate"].frame
        let legendHeight = normal.buttons["mix.legend.covid19"].frame.height
        normal.terminate()

        let app = reviewApp(largeText: true)
        app.launch()
        XCTAssertTrue(app.buttons["mix.source"].waitForExistence(timeout: 8))
        assertDashboardHeader(in: app)
        let text = app.staticTexts["dashboard.sampleDate"]
        XCTAssertTrue(text.exists)
        XCTAssertGreaterThan(text.frame.height, original.height * 1.15)
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(text.frame))
        XCTAssertFalse(text.label.contains("…"))
        capture("dashboard-header-large")
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .hitRegion])

        let covid = app.buttons["mix.legend.covid19"]
        revealBelow(covid, in: app)
        XCTAssertGreaterThanOrEqual(covid.frame.height, max(44, legendHeight))
        XCTAssertFalse(covid.label.contains("…"))
        capture("report-legend-large")
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .hitRegion])
        revealBelow(app.buttons["dashboard.preview"], in: app)
        XCTAssertEqual(app.buttons["dashboard.preview"].value as? String, "90 days")
        let report = app.buttons["dashboard.influenzaA"]
        revealBelow(report, in: app)
        report.tap()
        let legend = app.staticTexts["6-month forecast · 80% range"]
        XCTAssertTrue(legend.waitForExistence(timeout: 5))
        let control = app.switches["history.forecast"]
        XCTAssertTrue(control.frame.insetBy(dx: -1, dy: -1).contains(legend.frame))
        if app.frame.width < 600 {
            XCTAssertGreaterThan(legend.frame.height, 40, "The enlarged legend must wrap on a phone")
        } else {
            XCTAssertGreaterThan(legend.frame.height, 28, "The enlarged legend must scale on a tablet")
        }
        let level = app.staticTexts["High activity"]
        let change = app.staticTexts["Rising +55% · 14 days"]
        XCTAssertTrue(level.exists && change.exists)
        XCTAssertLessThanOrEqual(level.frame.maxY, change.frame.minY)
        try app.performAccessibilityAudit(for: [.textClipped])
    }

    @MainActor
    func testPerformanceBudgets() {
        let app = reviewApp()
        app.launchArguments.append("-BugChaserFirstLaunch")
        let start = ProcessInfo.processInfo.systemUptime
        app.launch()
        XCTAssertTrue(app.buttons["mix.legend.covid19"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["dashboard.preview"].exists)
        let launch = ProcessInfo.processInfo.systemUptime - start
        print("Launch to content including XCTest overhead: \(launch) s")
        XCTAssertLessThan(launch, 8)
        XCTAssertTrue(app.staticTexts["dashboard.refreshFailed"].waitForExistence(timeout: 4))
        let list = app.scrollViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        let options = XCTMeasureOptions()
        options.iterationCount = 2
        // XCTest discards a warm-up. Also bound the very first interaction.
        var round = 0
        // Use a fixed speed that reaches both ends of the longer dashboard.
        // testDashboardScrolling also exercises the standard fast swipe.
        let fling = XCUIGestureVelocity(rawValue: 3_200)
        var metrics: [XCTMetric] = [XCTMemoryMetric(application: app),
                                    XCTOSSignpostMetric.scrollingAndDecelerationMetric]
        if #available(iOS 26.0, *) { metrics.append(XCTHitchMetric(application: app)) }
        measure(metrics: metrics, options: options) {
            let began = ProcessInfo.processInfo.systemUptime
            list.swipeUp(velocity: fling)
            XCTAssertTrue(app.buttons["CDPH & CDC data and sync"].isHittable)
            list.swipeDown(velocity: fling)
            XCTAssertTrue(app.staticTexts["dashboard.sampleDate"].isHittable)
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            print("Scroll round \(round) including XCTest waits: \(elapsed) s")
            XCTAssertLessThan(elapsed, 9)
            round += 1
        }
        XCTAssertTrue(app.buttons["dashboard.preview"].exists)
        let covid = app.buttons["mix.legend.covid19"]
        XCTAssertTrue(covid.isHittable)
        let began = ProcessInfo.processInfo.systemUptime
        covid.tap()
        XCTAssertTrue(covid.wait(for: \.isSelected, toEqual: true, timeout: 2.5))
        let elapsed = ProcessInfo.processInfo.systemUptime - began
        print("Legend selection including XCTest waits: \(elapsed) s")
        XCTAssertLessThan(elapsed, 2.5)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testReportPercentageSpacing() throws {
        try checkReportPercentageSpacing(largeText: false)
    }

    @MainActor
    func testReportPercentageSpacingLargeText() throws {
        try checkReportPercentageSpacing(largeText: true)
    }

    @MainActor
    private func checkReportPercentageSpacing(largeText: Bool) throws {
        let app = reviewApp(largeText: largeText)
        app.launch()
        let chart = app.descendants(matching: .any)["mix.chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        // The norovirus sector covers reports 285–297 of 310, just left of twelve o'clock.
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.12)).tap()
        XCTAssertEqual(chart.value as? String, "Norovirus, 13 reports · 4.2% of total")
        capture(largeText ? "percentage-large" : "percentage")

        // Normalize the chart to 100 pixels. The hole is 61 pixels wide. Look for
        // clear space on both sides of the text in light and dark appearances.
        let screen = XCUIScreen.main.screenshot().image
        let rect = chart.frame.applying(CGAffineTransform(scaleX: screen.scale, y: screen.scale))
        let image = try XCTUnwrap(screen.cgImage?.cropping(to: rect))
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8,
                                            bytesPerRow: 100, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 100))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        let background = Int(pixels[30 * 100 + 50])
        let ink = (23...76).filter { x in
            (40...59).contains { y in abs(Int(pixels[y * 100 + x]) - background) > 60 }
        }
        XCTAssertFalse(ink.isEmpty)
        XCTAssertTrue(ink.allSatisfy { (26...73).contains($0) }, "Percentage too close to ring: \(ink)")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        expectReports(310, on: chart)
    }

    @MainActor
    func testReportMixSelectionAndFilters() {
        let seed: UInt64 = 20261224
        var random = SeededRandom(seed)
        let app = reviewApp()
        app.launch()
        let chart = app.descendants(matching: .any)["mix.chart"]
        let source = app.buttons["mix.source"]
        let period = app.buttons["mix.period"]
        let covid = app.buttons["mix.legend.covid19"]
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        expectReports(310, on: chart)
        XCTAssertEqual(source.value as? String, "All sources")
        XCTAssertEqual(period.value as? String, "90 days")

        // The first 90 of 310 reports are COVID-19. Tap inside its upper-right arc.
        let dx = CGFloat(random.int(76...80)) / 100
        let dy = CGFloat(random.int(22...26)) / 100
        chart.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
        XCTAssertTrue(covid.wait(for: \.isSelected, toEqual: true, timeout: 3),
                      "seed=\(seed), tap=(\(dx), \(dy))")
        let selected = chart.value as? String ?? ""
        XCTAssertTrue(selected.contains("COVID-19") && selected.contains("90") && selected.contains("%"), selected)
        capture("report-selection")
        app.buttons["mix.guide"].tap()
        XCTAssertTrue(app.staticTexts["What the slices mean"].waitForExistence(timeout: 4))
        app.buttons["Done"].tap()
        XCTAssertTrue(covid.isSelected)

        func choose(_ menu: XCUIElement, _ option: String, _ count: Int) {
            let context = "seed=\(seed), \(menu.identifier)=\(option)"
            menu.tap()
            let choice = app.buttons[option]
            XCTAssertTrue(choice.waitForExistence(timeout: 4), context)
            choice.tap()
            XCTAssertEqual(menu.value as? String, option, context)
            expectReports(count, on: chart, context: context)
            XCTAssertFalse(app.buttons["mix.detail"].exists, context)
        }

        // The same date range includes weekly lab results and one year-end case report.
        let scopes = [("Kern County", 284), ("Regional labs", 26), ("Test site", 270), ("Wastewater", 283)]
        for (name, count) in scopes.shuffled(using: &random) {
            choose(source, name, count)
            if name == "Wastewater" {
                let detections = app.switches["mix.detections"]
                XCTAssertTrue(detections.waitForExistence(timeout: 4))
                let control = detections.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5))
                control.tap()
                // Three viruses measured daily and one measles detection over 90 days.
                let detected = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "value == %@", "271 detection days"), object: chart)
                XCTAssertEqual(XCTWaiter.wait(for: [detected], timeout: 4), .completed)
                XCTAssertEqual(chart.label, "Detection days by disease")
                let measles = app.buttons["mix.legend.measles"]
                measles.tap()
                XCTAssertTrue(measles.isSelected)
                XCTAssertTrue(app.buttons["mix.detail"].label.contains("1 of 13 reporting days"))
                capture("report-detections")
                control.tap()
                expectReports(283, on: chart)
                XCTAssertFalse(measles.isSelected)
            }
        }
        choose(source, "All sources", 310)
        let periods = [("All history", 521), ("1 year", 519)]
        for (name, count) in periods.shuffled(using: &random) {
            choose(period, name, count)
        }
        choose(period, "30 days", 105)
        choose(source, "Test site", 90)
        XCTAssertEqual(app.buttons["dashboard.preview"].value as? String, "90 days")
        covid.tap()
        let detail = app.buttons["mix.detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 4))
        detail.tap()
        XCTAssertTrue(app.descendants(matching: .any)["history.chart"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.value as? String, "Test site")
        XCTAssertEqual(period.value as? String, "30 days")
        XCTAssertTrue(covid.isSelected)

        app.terminate()
        app.launch()
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        expectReports(310, on: chart)
        XCTAssertEqual(source.value as? String, "All sources")
        XCTAssertEqual(period.value as? String, "90 days")
        XCTAssertFalse(covid.isSelected)
    }

    @MainActor
    func testChartPreviewsAndReportDetails() {
        continueAfterFailure = false
        let seed: UInt64 = 20261224
        var random = SeededRandom(seed)
        let app = XCUIApplication()
        app.launchArguments = ["-BugChaserUITests", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let preview = app.buttons["dashboard.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10), "seed=\(seed)")
        capture("dashboard")
        for choice in ["1 year", "30 days", "Forecast"].shuffled(using: &random) + ["90 days"] {
            preview.tap()
            let button = app.buttons[choice]
            XCTAssertTrue(button.waitForExistence(timeout: 4), "seed=\(seed) choice=\(choice)")
            button.tap()
            XCTAssertEqual(preview.value as? String, choice)
            if choice == "Forecast" {
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Shading marks the 80% range"))
                    .firstMatch.waitForExistence(timeout: 4))
                capture("forecast")
            }
        }
        let reports = [("measles", "measles.chart"), ("valleyFever", "valley.chart"),
                       ("yewv-3x24", "regional.chart"), ("rgnm-fkqb", "regional.chart")]
        let dashboard = app.scrollViews.firstMatch
        dashboard.swipeUp(velocity: .fast)
        capture("reports")
        for (name, identifier) in reports.shuffled(using: &random) {
            let link = app.buttons["dashboard.\(name)"]
            XCTAssertTrue(link.waitForExistence(timeout: 5), "seed=\(seed) report=\(name)")
            link.tap()
            let chart = app.descendants(matching: .any)[identifier]
            XCTAssertTrue(chart.waitForExistence(timeout: 5))
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: identifier).count, 1,
                           "One adjustable chart for \(name), seed=\(seed)")
            capture(name)
            let initial = chart.value as? String
            let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            let end = chart.coordinate(withNormalizedOffset: CGVector(dx: CGFloat(random.int(70...85)) / 100, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: end)
            XCTAssertNotEqual(chart.value as? String, initial, "seed=\(seed) report=\(name)")
            if identifier != "regional.chart" {
                XCTAssertTrue((chart.value as? String)?.hasPrefix("Predicted") == true)
            }
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testPreviewSurvivesNavigationAndResetsOnRelaunch() throws {
        let app = reviewApp()
        app.launch()
        let preview = app.buttons["dashboard.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        XCTAssertEqual(preview.label, "Chart preview")
        preview.tap()
        app.buttons["Forecast"].tap()
        XCTAssertEqual(preview.value as? String, "Forecast")

        let influenza = app.buttons["dashboard.influenzaA"]
        revealBelow(influenza, in: app)
        influenza.tap()
        let toggle = app.switches["history.forecast"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.label, "Show 6-month forecast")
        let chart = app.descendants(matching: .any)["history.chart"]
        XCTAssertTrue(chart.label.contains("forecast"))
        XCTAssertTrue((chart.value as? String)?.hasPrefix("Actual") == true)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .textClipped])

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.value as? String, "Forecast")
        app.terminate()
        app.launch()
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        XCTAssertEqual(preview.value as? String, "90 days")
        revealBelow(influenza, in: app)
        XCTAssertTrue(influenza.isHittable)
    }

    @MainActor
    func testDashboardScrolling() {
        let app = XCUIApplication()
        app.launchArguments = ["-BugChaserUITests"]
        app.launch()
        let dashboard = app.scrollViews.firstMatch
        XCTAssertTrue(dashboard.waitForExistence(timeout: 15))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            let start = ProcessInfo.processInfo.systemUptime
            dashboard.swipeUp(velocity: .fast)
            dashboard.swipeDown(velocity: .fast)
            XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 9)
        }
    }

    @MainActor
    func testRandomizedDashboardNavigation() {
        continueAfterFailure = false
        let seed: UInt64 = 20261224
        var random = SeededRandom(seed)
        let app = XCUIApplication()
        app.launchArguments = ["-BugChaserUITests", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let info = app.buttons["Data and sync information"]
        XCTAssertTrue(info.waitForExistence(timeout: 15), "seed=\(seed)")

        let dashboard = app.scrollViews.firstMatch
        for _ in 0..<2 {
            dashboard.swipeUp(velocity: .fast)
            dashboard.swipeDown(velocity: .fast)
            XCTAssertTrue(info.isHittable)
        }
        for card in ["covid19", "influenzaA", "influenzaB"].shuffled(using: &random) {
            let frames = ["30D", "1Y"].shuffled(using: &random) + ["90D"]
            let dx = CGFloat(random.int(80...90)) / 100
            XCTContext.runActivity(named: "seed=\(seed), card=\(card), frames=\(frames), drag=\(dx)") { _ in
                let link = app.buttons["dashboard.\(card)"]
                revealBelow(link, in: app)
                link.tap()
                let chart = app.descendants(matching: .any)["history.chart"]
                XCTAssertTrue(chart.waitForExistence(timeout: 6))
                if card == "influenzaA" {
                    capture("detail")
                    let toggle = app.switches["history.forecast"]
                    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
                    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                    XCTAssertFalse(chart.label.contains("forecast"))
                    capture("samples")
                    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                    XCTAssertTrue(chart.label.contains("forecast"))
                }
                for frame in frames {
                    let button = app.segmentedControls.buttons[frame]
                    button.tap()
                    XCTAssertTrue(button.isSelected)
                    XCTAssertTrue(chart.label.contains(frame))
                    XCTAssertTrue((chart.value as? String)?.hasPrefix("Actual") == true)
                    let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.5))
                    let end = chart.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.5))
                    start.press(forDuration: 0.1, thenDragTo: end)
                    XCTAssertTrue((chart.value as? String)?.hasPrefix("Predicted") == true)
                }
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(info.waitForExistence(timeout: 4))
            }
        }
        dashboard.swipeDown(velocity: .fast)
        info.tap()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        capture("sync")
        app.buttons["Refresh Data"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn’t refresh"))
            .firstMatch.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(info.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["dashboard.refreshFailed"].waitForExistence(timeout: 4))
        expectReports(310, on: app.descendants(matching: .any)["mix.chart"])
        XCTAssertEqual(app.state, .runningForeground)
    }
}
