import XCTest

final class ChartInteractionUITests: XCTestCase {
    private func launchFixture(overview: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("--chart-interaction-fixture")
        if overview { app.launchArguments.append("--chart-overview-fixture") }
        app.launch()
        return app
    }

    private func value(of element: XCUIElement) -> String {
        element.value as? String ?? ""
    }

    func testOverviewTapAndPanWorkBeforeAnyAnnotationExists() {
        assertTapAndHorizontalPan(overview: true)
    }

    func testTapAndHorizontalPanSelectRealChartWithoutSwitchingTab() {
        assertTapAndHorizontalPan(overview: false)
    }

    private func assertTapAndHorizontalPan(overview: Bool) {
        let app = launchFixture(overview: overview)
        let chart = app.descendants(matching: .any)["fixture-trend"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        let initial = value(of: chart)
        let left = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        let right = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        left.tap()
        let tapped = value(of: chart)
        XCTAssertNotEqual(tapped, initial, "Tap must reach the actual TrendChart selection")
        XCTAssertTrue(tapped.contains("bpm"))
        left.press(forDuration: 0.01, thenDragTo: right)
        let dragged = value(of: chart)
        XCTAssertNotEqual(dragged, tapped, "Horizontal drag must update the selected reading")
        XCTAssertTrue(dragged.contains("bpm"))
        XCTAssertEqual(app.staticTexts["fixture-tab"].label, "tab-0")
        // A chart-originated edge drag must also stay on this tab.
        let chartY = (chart.frame.midY - app.frame.minY) / app.frame.height
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: chartY))
            .press(forDuration: 0.01, thenDragTo: left)
        XCTAssertEqual(app.staticTexts["fixture-tab"].label, "tab-0")
    }

    func testVerticalPanScrollsAndOutsideEdgeSwipeNavigates() {
        let app = launchFixture()
        let chart = app.descendants(matching: .any)["fixture-trend"].firstMatch
        let probe = app.staticTexts["fixture-scroll-probe"]
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        XCTAssertTrue(probe.exists)
        let initialY = probe.frame.minY
        let lower = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.85))
        let upper = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.1))
        lower.press(forDuration: 0.01, thenDragTo: upper)
        XCTAssertLessThan(probe.frame.minY, initialY - 30, "Vertical chart drag must scroll the parent")
        XCTAssertEqual(app.staticTexts["fixture-tab"].label, "tab-0")
        // Scroll back to the header; a leftward swipe from the right edge belongs to navigation.
        app.swipeDown()
        let header = app.staticTexts["fixture-tab"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        let y = (header.frame.midY - app.frame.minY) / app.frame.height
        XCTAssertTrue(header.isHittable)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: y))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: y))
        edge.press(forDuration: 0.01, thenDragTo: end)
        XCTAssertEqual(header.label, "tab-3")
    }
}
