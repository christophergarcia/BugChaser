import UIKit
import XCTest

final class BugChaserUITests: XCTestCase {

    @MainActor
    func testRadarPreview() {
        let app = reviewApp()
        app.launchArguments.append("-RadarPreview")
        app.launch()
        let flu = app.buttons["radar.influenzaA"]
        XCTAssertTrue(flu.waitForExistence(timeout: 10))
        flu.tap()
        let detail = app.navigationBars["Influenza A"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertFalse(app.buttons["How radar works"].exists)
        XCTAssertTrue(detail.buttons["How to read the chart"].isHittable)
        detail.buttons.firstMatch.tap()
        app.buttons["Regional"].firstMatch.tap()
        XCTAssertFalse(flu.exists)
        app.buttons["radar.norovirus"].tap()
        XCTAssertTrue(app.staticTexts["Last 12 weeks"].waitForExistence(timeout: 5))
        let guide = app.navigationBars.buttons["How to read the chart"]
        XCTAssertTrue(guide.isHittable)
        guide.tap()
        XCTAssertTrue(app.navigationBars["How Outbreak Radar works"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRadarDashboard() {
        let app = reviewApp()
        app.launch()
        let button = app.buttons["dashboard.radar"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        XCTAssertTrue(app.staticTexts["Insufficient data"].waitForExistence(timeout: 5))
        app.buttons["radar.covid19"].tap()
        XCTAssertTrue(app.staticTexts["Older report"].waitForExistence(timeout: 5))
        let watch = app.buttons["Add to watchlist"]
        revealBelow(watch, in: app)
        watch.tap()
        XCTAssertTrue(app.buttons["Remove from watchlist"].exists)
    }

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
    func testDashboardCustomizationPersists() {
        let app = reviewApp()
        app.launchEnvironment["DashboardTestSession"] = UUID().uuidString
        app.launch()
        let customize = app.buttons["dashboard.customize"]
        XCTAssertTrue(customize.waitForExistence(timeout: 8))
        customize.tap()
        let toggle = app.switches["show.covid19"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["Done"].tap()
        let chart = app.descendants(matching: .any)["mix.chart"]
        expectReports(272, on: chart)
        XCTAssertFalse(app.buttons["mix.legend.covid19"].exists)
        app.terminate()
        app.launch()
        expectReports(272, on: chart)
        customize.tap()
        app.buttons["dashboard.restore"].tap()
        app.buttons["Done"].tap()
        expectReports(362, on: chart)
        XCTAssertTrue(app.buttons["mix.legend.covid19"].exists)
    }

    @MainActor
    func testSamplingAreasFilter() {
        let app = reviewApp()
        app.launchArguments.append("-SamplingAreas")
        app.launch()
        let map = app.buttons["dashboard.map"]
        XCTAssertTrue(map.waitForExistence(timeout: 8))
        map.tap()
        let west = app.buttons["area.west"]
        XCTAssertTrue(west.waitForExistence(timeout: 10))
        let reset = app.buttons["Reset map"]
        XCTAssertTrue(reset.exists)
        XCTAssertFalse(reset.isEnabled)
        let surface = app.maps.firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 4))
        surface.swipeLeft()
        XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: true, timeout: 4))
        reset.tap()
        XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: false, timeout: 4))
        west.tap()
        XCTAssertTrue(west.isSelected)
        XCTAssertTrue(app.staticTexts["RSV"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Older sample")).firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "West Bakersfield"
        shot.lifetime = .keepAlways
        add(shot)
        let filter = app.buttons["area.filter"]
        revealBelow(filter, in: app)
        filter.tap()
        expectReports(90, on: app.descendants(matching: .any)["mix.chart"])
        XCTAssertEqual(app.buttons["mix.source"].value as? String, "Kern (West Bakersfield)")
        XCTAssertTrue(app.buttons["mix.legend.rsv"].exists)
        XCTAssertFalse(app.buttons["mix.legend.covid19"].exists)
    }

    @MainActor
    func testTrendComparison() throws {
        let app = reviewApp()
        app.launchArguments.append("-ComparisonSeasons")
        app.launch()
        let open = app.buttons["compare.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        revealBelow(open, in: app)
        open.tap()
        let overlay = app.buttons["compare.overlay"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 5))
        let first = app.buttons["compare.disease.0"]
        let second = app.buttons["compare.disease.1"]
        if app.frame.width >= 380 {
            XCTAssertLessThanOrEqual(first.frame.maxX, second.frame.minX)
        } else {
            XCTAssertLessThanOrEqual(first.frame.maxY, second.frame.minY)
        }
        second.tap()
        XCTAssertFalse(app.buttons["Influenza B"].exists)
        app.buttons["Valley fever"].tap()
        app.segmentedControls.buttons["1Y"].tap()
        overlay.tap()
        app.buttons["1 year ago"].tap()
        let chart = app.descendants(matching: .any)["compare.plot.0"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 4))
        let previous = app.descendants(matching: .any)["compare.covid19.earlier"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 3))
        XCTAssertTrue(previous.label.contains("Mar 1, 2023"), previous.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Trend comparison"
        shot.lifetime = .keepAlways
        add(shot)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45)).tap()
        let reset = app.buttons["Reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3))
        revealBelow(reset, in: app)
        reset.tap()
        XCTAssertFalse(reset.exists)
    }

    @MainActor
    func testComparisonAtLargeText() throws {
        let app = reviewApp(largeText: true)
        app.launch()
        XCTAssertTrue(app.buttons["mix.source"].waitForExistence(timeout: 8))
        let open = app.buttons["compare.open"]
        revealBelow(open, in: app)
        open.tap()
        let first = app.buttons["compare.disease.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let second = app.buttons["compare.disease.1"]
        XCTAssertGreaterThan(second.frame.minY, first.frame.maxY)
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
    }

    @MainActor
    func testWatchlistSelection() {
        let app = reviewApp()
        // Opening a widget URL cold-launches the isolated test store.
        app.open(URL(string: "bugchaser://watchlist")!)
        let covid = app.switches["watch.covid19"].firstMatch
        XCTAssertTrue(covid.waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["Activity alerts"].firstMatch.isEnabled)
        covid.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.switches["Activity alerts"].firstMatch.isEnabled)
        app.buttons["Done"].tap()
        app.buttons["Watchlist"].tap()
        XCTAssertTrue(covid.waitForExistence(timeout: 5))
        XCTAssertEqual(covid.value as? String, "1")
        app.buttons["Watching (1)"].tap()
        XCTAssertTrue(covid.exists)
        XCTAssertFalse(app.switches["watch.influenzaA"].firstMatch.exists)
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
        expectReports(362, on: chart)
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

        // Verify Data & sync sheet reports all nine offline feeds.
        app.buttons["Data and sync information"].tap()
        let error = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn’t refresh")).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        for name in ["CDPH wastewater", "CDC measles", "CDPH Valley fever", "CDC Norovirus", "CDC Rhinovirus",
                     "CDC HMPV", "CDC Respiratory adenovirus", "CDC Rotavirus", "CDC Enteric adenovirus"] {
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
                      ("hmpv", "HMPV"), ("entericAdenovirus", "Enteric adenovirus"),
                      ("measles", "Measles"), ("valleyFever", "Valley fever")]
        for (key, title) in series.shuffled(using: &rng) {
            let item = app.buttons["mix.legend.\(key)"]
            item.tap()
            revealBelow(app.buttons["mix.detail"], in: app)
            app.buttons["mix.detail"].tap()
            let heading = app.staticTexts["Year-over-year comparison"]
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
            for name in ["CDPH wastewater", "CDC measles", "Valley fever cases", "Norovirus", "Rhinovirus / enterovirus",
                         "HMPV", "Respiratory adenovirus", "Rotavirus", "Enteric adenovirus"] {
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
        // XCTest scrolls obscured rows into view while reporting contrast issues.
        // Audit again at the new position if it moved the footer during the scan.
        let initialY = text.frame.minY
        var moved = false
        try app.performAccessibilityAudit(for: [.textClipped, .contrast]) { issue in
            guard issue.auditType == .contrast, text.exists, abs(text.frame.minY - initialY) > 1 else { return false }
            moved = true
            return true
        }
        if moved { try app.performAccessibilityAudit(for: [.textClipped, .contrast]) }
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
