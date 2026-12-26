import UIKit
import XCTest

final class BugChaserUITests: XCTestCase {

    @MainActor
    private func reviewApp(largeText: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-BugChaserUITests"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        }
        return app
    }

    @MainActor
    private func revealBelow(_ target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if target.exists && target.isHittable { return }
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(target.isHittable, "Could not reach \(target.identifier)")
    }

    @MainActor
    private func expectReports(_ count: Int, on chart: XCUIElement, context: String = "") {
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
    func testCoreDashboardAndReportFlows() throws {
        let app = reviewApp()
        app.launchArguments.append("-BugChaserFirstLaunch")
        app.launch()

        // First-launch offline sync preserves bundled data and surfaces the failure state.
        let status = app.staticTexts["dashboard.refreshFailed"]
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertTrue(status.label.contains("Showing saved data"))
        assertDashboardHeader(in: app)

        let chart = app.descendants(matching: .any)["mix.chart"]
        XCTAssertEqual(chart.label, "Reports by disease")
        expectReports(310, on: chart)
        try app.performAccessibilityAudit(for: [.textClipped, .contrast, .sufficientElementDescription, .hitRegion])

        // Exercise Reports by disease selection and drill into detail chart.
        let covid = app.buttons["mix.legend.covid19"]
        covid.tap()
        XCTAssertTrue(covid.isSelected)
        let detail = app.buttons["mix.detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 4))
        detail.tap()

        // Wastewater detail: forecast chart, timeframe switch, and interactive scrub.
        let historyChart = app.descendants(matching: .any)["history.chart"]
        XCTAssertTrue(historyChart.waitForExistence(timeout: 5))
        XCTAssertTrue(historyChart.label.contains("forecast"))
        let frame30 = app.segmentedControls.buttons["30D"]
        frame30.tap()
        XCTAssertTrue(frame30.isSelected)
        XCTAssertTrue((historyChart.value as? String)?.hasPrefix("Actual") == true)
        historyChart.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: historyChart.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue((historyChart.value as? String)?.hasPrefix("Predicted") == true)
        app.navigationBars.buttons.firstMatch.tap()

        // Source filter and Detection days toggle.
        let source = app.buttons["mix.source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap()
        let wastewater = app.buttons["Wastewater"]
        XCTAssertTrue(wastewater.waitForExistence(timeout: 4))
        wastewater.tap()
        expectReports(283, on: chart, context: "Wastewater source")

        let detections = app.switches["mix.detections"]
        XCTAssertTrue(detections.waitForExistence(timeout: 4))
        detections.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let detected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "271 detection days"), object: chart)
        XCTAssertEqual(XCTWaiter.wait(for: [detected], timeout: 4), .completed)

        // Verify Data & sync sheet reports all five offline sources.
        app.buttons["Data and sync information"].tap()
        let error = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn’t refresh")).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        for name in ["CDPH wastewater", "CDC measles", "CDPH Valley fever", "CDC norovirus", "CDC rhinovirus"] {
            XCTAssertTrue(error.label.contains(name), "Missing first-launch request for \(name)")
        }
        app.buttons["Done"].tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testAccessibilityLargeText() throws {
        let app = reviewApp(largeText: true)
        app.launch()
        XCTAssertTrue(app.buttons["mix.source"].waitForExistence(timeout: 8))
        assertDashboardHeader(in: app)

        let text = app.staticTexts["dashboard.sampleDate"]
        XCTAssertTrue(text.exists)
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(text.frame))
        XCTAssertFalse(text.label.contains("…"))

        let covid = app.buttons["mix.legend.covid19"]
        revealBelow(covid, in: app)
        XCTAssertGreaterThanOrEqual(covid.frame.height, 44)
        XCTAssertFalse(covid.label.contains("…"))
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .hitRegion])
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
        var round = 0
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
}
