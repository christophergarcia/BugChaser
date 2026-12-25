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
    func testAccessibility() throws {
        let app = reviewApp()
        app.launch()
        XCTAssertTrue(app.buttons["dashboard.preview"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["dashboard.preview"].value as? String, "90 days")
        // Audit the control tree. Verify actual scaled geometry in a second launch below.
        try app.performAccessibilityAudit(for: [.elementDetection, .hitRegion, .sufficientElementDescription, .trait, .contrast])
    }

    @MainActor
    func testAccessibilityLargeText() throws {
        let normal = reviewApp()
        normal.launch()
        XCTAssertTrue(normal.buttons["dashboard.preview"].waitForExistence(timeout: 8))
        let original = normal.staticTexts["Kern County"].frame
        normal.terminate()

        let app = reviewApp(largeText: true)
        app.launch()
        XCTAssertTrue(app.buttons["dashboard.preview"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["dashboard.preview"].value as? String, "90 days")
        let text = app.staticTexts["Kern County"]
        XCTAssertTrue(text.exists)
        XCTAssertGreaterThan(text.frame.height, original.height * 1.15)
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(text.frame))
        XCTAssertFalse(text.label.contains("…"))
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .hitRegion])

        let report = app.buttons["dashboard.influenzaA"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        report.tap()
        let legend = app.staticTexts["6-month forecast · 80% range"]
        XCTAssertTrue(legend.waitForExistence(timeout: 5))
        let control = app.switches["history.forecast"]
        XCTAssertTrue(control.frame.insetBy(dx: -1, dy: -1).contains(legend.frame))
        XCTAssertGreaterThan(legend.frame.height, 40, "The enlarged legend must wrap inside its switch label")
        let level = app.staticTexts["High activity"]
        let change = app.staticTexts["Rising +55% · 14 days"]
        XCTAssertTrue(level.exists && change.exists)
        XCTAssertLessThanOrEqual(level.frame.maxY, change.frame.minY)
        try app.performAccessibilityAudit(for: [.textClipped])
    }

    @MainActor
    func testPerformanceBudgets() {
        let app = reviewApp()
        let start = ProcessInfo.processInfo.systemUptime
        app.launch()
        XCTAssertTrue(app.buttons["dashboard.preview"].waitForExistence(timeout: 8))
        let launch = ProcessInfo.processInfo.systemUptime - start
        print("Launch to content including XCTest overhead: \(launch) s")
        XCTAssertLessThan(launch, 8)
        let list = app.scrollViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        let options = XCTMeasureOptions()
        options.iterationCount = 2
        // XCTest discards a warm-up. Also bound the very first interaction.
        var round = 0
        measure(metrics: [XCTMemoryMetric(application: app),
                          XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            let began = ProcessInfo.processInfo.systemUptime
            list.swipeUp(velocity: .fast)
            list.swipeDown(velocity: .fast)
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            print("Scroll round \(round) including XCTest waits: \(elapsed) s")
            XCTAssertLessThan(elapsed, 9)
            round += 1
        }
        XCTAssertTrue(app.buttons["dashboard.preview"].exists)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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

        app.buttons["dashboard.influenzaA"].tap()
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
        XCTAssertTrue(app.buttons["dashboard.influenzaA"].isHittable)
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
            dashboard.swipeUp(velocity: .fast)
            dashboard.swipeDown(velocity: .fast)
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
                XCTAssertTrue(link.waitForExistence(timeout: 4))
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
        XCTAssertEqual(app.state, .runningForeground)
    }
}
