import UIKit
import XCTest

final class BugChaserUITests: XCTestCase {

    @MainActor
    func testAreaActivityChart() {
        XCUIDevice.shared.orientation = .portrait
        let app = reviewApp()
        app.launch()
        let covid = app.buttons["mix.legend.covid19"]
        XCTAssertTrue(covid.waitForExistence(timeout: 8))
        covid.tap()
        app.buttons["mix.detail"].tap()
        let chart = app.descendants(matching: .any)["activity.chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        if chart.frame.maxY > app.frame.maxY {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(app.frame.contains(chart.frame))
        let latest = chart.value as? String
        for name in ["Kern County", "California", "United States"] {
            XCTAssertTrue(latest?.contains(name) == true)
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Wastewater activity by area"
        shot.lifetime = .keepAlways
        add(shot)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
        XCTAssertNotEqual(chart.value as? String, latest)
    }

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

        assertDashboardHeader(in: app)

        let chart = app.descendants(matching: .any)["mix.chart"]
        XCTAssertEqual(chart.label, "Reports by disease")
        expectReports(310, on: chart)
        let heading = app.staticTexts["Wastewater"].frame
        if heading.minY > chart.frame.maxY && app.frame.contains(heading) {
            // Compare the actual stroke and glyph, since their layout frames omit optical spacing.
            let screenshot = app.screenshot().image
            let image = try XCTUnwrap(screenshot.cgImage)
            let scale = CGFloat(image.width) / app.frame.width
            func firstInk(in rect: CGRect) throws -> Int {
                let crop = try XCTUnwrap(image.cropping(to: rect.applying(.init(scaleX: scale, y: scale)).integral))
                let bitmap = try XCTUnwrap(CGContext(data: nil, width: crop.width, height: crop.height,
                    bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                bitmap.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
                let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
                for x in 1..<crop.width {
                    for y in 0..<crop.height {
                        let row = y * crop.width * 4 + 1
                        if abs(Int(pixels[row + x * 4]) - Int(pixels[row])) > 15 { return x }
                    }
                }
                XCTFail("No visible edge in screenshot")
                return -1
            }
            let strip = CGRect(x: heading.minX - 6, y: heading.minY, width: 18, height: heading.height)
            let border = try firstInk(in: strip.offsetBy(dx: 0, dy: chart.frame.midY - strip.midY))
            XCTAssertEqual(border, try firstInk(in: strip) - 5)
        }
        // On short displays the audit samples only the top pixels of the first trend.
        let trend = app.staticTexts["-17%"].firstMatch
        if trend.exists && trend.frame.maxY > app.frame.maxY && trend.frame.minY < app.frame.maxY {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.8))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -80)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertTrue(app.frame.contains(trend.frame))
        }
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
        let back = app.buttons["BackButton"]
        if back.exists { back.tap() } else { app.navigationBars.buttons.firstMatch.tap() }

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
    private func previewReport(in app: XCUIApplication, expectedTitle: String) throws {
        let open = app.buttons["report.preview"]
        revealBelow(open, in: app)
        let start = ProcessInfo.processInfo.systemUptime
        open.tap()
        let image = app.images["report.image"]
        XCTAssertTrue(image.waitForExistence(timeout: 5))
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        print("Report preview including XCTest waits: \(elapsed) s")
        XCTAssertLessThan(elapsed, 5)
        XCTAssertTrue(image.label.contains(expectedTitle))
        XCTAssertGreaterThan(image.frame.height, 150)
        XCTAssertTrue(app.buttons["report.share"].isHittable)
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
        let close = app.buttons["Close"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 3))
        close.tap()
        XCTAssertTrue(image.waitForNonExistence(timeout: 4))
    }

    @MainActor
    func testReportPreviews() throws {
        let app = reviewApp()
        app.launch()
        XCTAssertTrue(app.buttons["mix.source"].waitForExistence(timeout: 8))
        try previewReport(in: app, expectedTitle: "Reports by disease")
        var rng = SeededRandom(20261227)
        let series = [("covid19", "COVID-19"), ("norovirus", "Norovirus"),
                      ("measles", "Measles"), ("valleyFever", "Valley fever")]
        for (key, title) in series.shuffled(using: &rng) {
            let item = app.buttons["mix.legend.\(key)"]
            item.tap()
            app.buttons["mix.detail"].tap()
            let heading = app.staticTexts["This time last year"]
            revealBelow(heading, in: app)
            if key == "covid19" || key == "measles" {
                XCTAssertTrue(app.staticTexts["comparison.missing"].exists)
            } else {
                XCTAssertFalse(app.staticTexts["comparison.missing"].exists)
            }
            try previewReport(in: app, expectedTitle: title)
            let back = app.buttons["BackButton"]
            if back.exists { back.tap() } else { app.navigationBars.buttons.firstMatch.tap() }
        }
    }

    @MainActor
    func testLastSyncedRows() throws {
        for largeText in [false, true] {
            let app = reviewApp(largeText: largeText)
            if !largeText { app.launchArguments.append("-BugChaserFirstLaunch") }
            app.launch()
            app.buttons["Data and sync information"].tap()
            let first = app.otherElements["sync.CDPH wastewater"]
            XCTAssertTrue(first.waitForExistence(timeout: 5))
            var previous: CGRect?
            for name in ["CDPH wastewater", "CDC measles", "Valley fever cases", "Norovirus", "Rhinovirus / enterovirus"] {
                let row = app.otherElements["sync.\(name)"]
                let prefix = "\(name), "
                XCTAssertTrue(row.label.hasPrefix(prefix))
                let stamp = row.label.dropFirst(prefix.count)
                XCTAssertFalse(stamp.isEmpty)
                XCTAssertEqual(stamp.hasPrefix("Never,"), !largeText)
                XCTAssertTrue(stamp.contains("days old"))
                let frame = row.frame
                XCTAssertGreaterThan(frame.height, 30)
                if !largeText { XCTAssertLessThan(frame.height, 39) }
                if let previous {
                    XCTAssertEqual(frame.minX, previous.minX, accuracy: 1)
                    XCTAssertGreaterThanOrEqual(frame.minY - previous.maxY, 16)
                }
                previous = frame
            }
            try app.performAccessibilityAudit(for: [.textClipped, .contrast, .sufficientElementDescription]) { issue in
                // The system glass toolbar button is outside the source list under test.
                issue.auditType == .contrast && issue.element?.label == "Done"
            }
            let list = app.scrollViews.firstMatch
            for _ in 0..<2 {
                list.swipeUp(velocity: .fast)
                XCTAssertFalse(first.isHittable)
                list.swipeDown(velocity: .fast)
                XCTAssertTrue(first.isHittable)
            }
            app.buttons["Done"].tap()
        }
    }

    @MainActor
    func testAccessibilityLargeText() throws {
        let app = reviewApp(largeText: true)
        app.launch()
        XCTAssertTrue(app.buttons["mix.source"].waitForExistence(timeout: 8))
        assertDashboardHeader(in: app)

        let covid = app.buttons["mix.legend.covid19"]
        revealBelow(covid, in: app)
        XCTAssertGreaterThanOrEqual(covid.frame.height, 44)
        XCTAssertFalse(covid.label.contains("…"))
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .hitRegion])

        try checkSampleFooter(in: app)
    }

    @MainActor
    func testSampleFooter() throws {
        let app = reviewApp()
        app.launchArguments.append("-BugChaserFirstLaunch")
        app.launch()
        XCTAssertTrue(app.buttons["mix.source"].waitForExistence(timeout: 8))
        try checkSampleFooter(in: app)
        // First-launch offline sync preserves bundled data and surfaces the failure state.
        let status = app.staticTexts["dashboard.refreshFailed"]
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertTrue(status.label.contains("Showing saved data"))
        XCTAssertGreaterThanOrEqual(status.frame.minY, app.staticTexts["dashboard.sampleDate"].frame.maxY)
    }

    @MainActor
    private func checkSampleFooter(in app: XCUIApplication) throws {
        let list = app.scrollViews.firstMatch
        let text = app.staticTexts["dashboard.sampleDate"]
        for _ in 0..<8 {
            list.swipeUp(velocity: XCUIGestureVelocity(rawValue: 3_200))
            if text.exists && text.isHittable { break }
        }
        XCTAssertTrue(text.isHittable)
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(text.frame))
        XCTAssertFalse(text.label.contains("…"))

        let sync = app.buttons["CDPH & CDC data and sync"]
        XCTAssertTrue(sync.isHittable)
        XCTAssertGreaterThanOrEqual(text.frame.minY, sync.frame.maxY)
        XCTAssertTrue(text.label.hasPrefix("Latest wastewater sample"))
        try app.performAccessibilityAudit(for: [.textClipped, .contrast])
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
            XCTAssertTrue(app.staticTexts["dashboard.sampleDate"].isHittable)
            list.swipeDown(velocity: fling)
            XCTAssertTrue(app.buttons["mix.source"].isHittable)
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
