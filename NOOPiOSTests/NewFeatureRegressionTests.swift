import XCTest
import CoreGraphics
import UIKit
import WhoopStore
import StrandAnalytics
@testable import NOOPiOS

@MainActor
final class NewFeatureRegressionTests: XCTestCase {
    func testRootTabSwipeRejectsPushedScreensAndInvalidTabsBeforeRecognition() {
        for tab in 0...4 {
            XCTAssertFalse(RootTabView.allowsRootTabSwipe(tab: tab, atRoot: false))
            XCTAssertEqual(RootTabView.allowsRootTabSwipe(tab: tab, atRoot: true), true)
            XCTAssertFalse(RootTabView.admitsRootTabSwipeStart(tab: tab, atRoot: false,
                                                            startX: 0, width: 390))
        }
        XCTAssertFalse(RootTabView.allowsRootTabSwipe(tab: -1, atRoot: true))
        XCTAssertFalse(RootTabView.allowsRootTabSwipe(tab: 5, atRoot: true))
    }

    func testTodaySleepAndTrendsReserveInteriorDayAndChartDragsButAdmitEdgeTabSwipes() {
        for tab in [0, 3, 1] {
            for x: CGFloat in [0, 12, 24, 366, 378, 390] {
                XCTAssertTrue(RootTabView.admitsRootTabSwipeStart(tab: tab, atRoot: true,
                                                               startX: x, width: 390))
            }
            for x: CGFloat in [25, 100, 195, 365] {
                XCTAssertFalse(RootTabView.admitsRootTabSwipeStart(tab: tab, atRoot: true,
                                                                startX: x, width: 390))
            }
        }
        for tab in [2, 4] {
            XCTAssertTrue(RootTabView.admitsRootTabSwipeStart(tab: tab, atRoot: true,
                                                           startX: 195, width: 390))
        }
        XCTAssertFalse(RootTabView.admitsRootTabSwipeStart(tab: 0, atRoot: true, startX: -1, width: 390))
        XCTAssertFalse(RootTabView.admitsRootTabSwipeStart(tab: 0, atRoot: true, startX: 0, width: 0))
    }

    func testTabSwipeRequiresDeliberateHorizontalTravel() {
        XCTAssertTrue(RootTabView.isHorizontalTabSwipe(dx: -80, dy: 20))
        XCTAssertTrue(RootTabView.isHorizontalTabSwipe(dx: 80, dy: -20))
        XCTAssertFalse(RootTabView.isHorizontalTabSwipe(dx: 60, dy: 0))
        XCTAssertFalse(RootTabView.isHorizontalTabSwipe(dx: 80, dy: 60))
        XCTAssertFalse(RootTabView.isHorizontalTabSwipe(dx: 0, dy: 100))
    }

    func testRootSwipeRecognizerReusesHostAndDisablesBeforeAPushedScreen() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.loadViewIfNeeded()
        let marker = RootTabSwipeBridge.Marker(frame: host.view.bounds)
        host.view.addSubview(marker)
        let originalCount = host.view.gestureRecognizers?.count ?? 0
        let coordinator = RootTabSwipeBridge.Coordinator(.init(tab: 0, atRoot: true, onSwipe: { _ in }))
        coordinator.install(from: marker)
        let attached = host.view.gestureRecognizers?.last
        XCTAssertNotNil(attached)
        XCTAssertEqual(host.view.gestureRecognizers?.count, originalCount + 1)
        XCTAssertEqual(attached?.isEnabled, true)
        let dayPan = UIPanGestureRecognizer()
        XCTAssertFalse(coordinator.gestureRecognizer(attached!, shouldRecognizeSimultaneouslyWith: dayPan))
        XCTAssertTrue(coordinator.gestureRecognizer(attached!, shouldBeRequiredToFailBy: dayPan))
        coordinator.configuration = .init(tab: 0, atRoot: false, onSwipe: { _ in })
        coordinator.install(from: marker)
        XCTAssertEqual(host.view.gestureRecognizers?.count, originalCount + 1)
        XCTAssertEqual(attached?.isEnabled, false)
        coordinator.configuration = .init(tab: 1, atRoot: true, onSwipe: { _ in })
        coordinator.install(from: marker)
        XCTAssertEqual(attached?.isEnabled, true)
        coordinator.detach()
        XCTAssertEqual(host.view.gestureRecognizers?.count ?? 0, originalCount)
    }

    func testPlanAndMoreSwipesRemainAdjacent() {
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: 2, forward: true), 4)
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: 4, forward: false), 2)
    }

    func testCoachDeepLinkUsesPlanAndHonorsTheMasterSwitch() {
        let route = RootTabView.coachPlanRoute(coachEnabled: true)
        XCTAssertEqual(route?.tab, 2)
        XCTAssertEqual(route?.destination, .coach)
        XCTAssertNil(RootTabView.coachPlanRoute(coachEnabled: false))
    }

    func testRootTabSwipesStayWithinVisibleTabsAtEitherEnd() {
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: 0, forward: false), 0)
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: 4, forward: true), 4)
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: 2, forward: false), 1)
        let visible = [0, 3, 1, 2, 4]
        for (index, tab) in visible.enumerated() {
            XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: tab, forward: true), visible[min(index + 1, visible.count - 1)])
            XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: tab, forward: false), visible[max(index - 1, 0)])
        }
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: -1, forward: true), -1)
        XCTAssertEqual(RootTabView.rootTabSwipeDestination(from: 5, forward: false), 5)
    }

    func testDevicesProjectionIgnoresBiometricsButTracksCommandSafety() {
        let live = LiveState()
        let initial = DevicesLiveFields(live: live)
        live.heartRate = 120
        live.rr = [500]
        XCTAssertEqual(DevicesLiveFields(live: live), initial)
        live.connected = true
        let connected = DevicesLiveFields(live: live)
        XCTAssertNotEqual(connected, initial)
        live.encryptedBond = true
        let paired = DevicesLiveFields(live: live)
        XCTAssertNotEqual(paired, connected)
        live.strapBroadcastStatus = .requesting
        XCTAssertNotEqual(DevicesLiveFields(live: live), paired)
    }

    private func history() -> [DailyMetric] {
        (1...28).map { index in
            DailyMetric(day: String(format: "2026-11-%02d", index), totalSleepMin: 480,
                        efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil,
                        disturbances: nil, restingHr: index.isMultiple(of: 2) ? 52 : 54,
                        avgHrv: index.isMultiple(of: 2) ? 60 : 64, recovery: 75,
                        strain: 10, exerciseCount: nil)
        }
    }

    func testReadinessSurvivesRolloverUsingChargesLabelledNight() throws {
        let days = history()
        let selected = "2026-11-29"
        let prior = TodayView.lastScoredRecoveryDay(
            days: days, selectedDayKey: selected, isToday: true,
            todayScored: false, isCalibrating: false)
        let priorKey = try XCTUnwrap(prior?.day)
        XCTAssertEqual(ReadinessEngine.evaluate(days: days, today: selected).level, .insufficient)
        let result = LiquidTodayView.resolveReadiness(
            days: days, selectedDayKey: selected, carriedDayKey: priorKey)
        XCTAssertNotNil(result.score)
        XCTAssertEqual(result, ReadinessEngine.evaluate(days: days, today: priorKey))
    }

    func testMissingHistoricalDayCannotBorrowTodaysReadiness() {
        let days = history()
        let selected = "2026-10-31"
        let prior = TodayView.lastScoredRecoveryDay(
            days: days, selectedDayKey: selected, isToday: false,
            todayScored: false, isCalibrating: false)
        XCTAssertNil(prior)
        let result = LiquidTodayView.resolveReadiness(
            days: days, selectedDayKey: selected, carriedDayKey: prior?.day)
        XCTAssertNil(result.score)
        XCTAssertEqual(result.level, .insufficient)
    }

    func testNewlyScoredDaySupersedesCarriedReadiness() {
        let days = history()
        let selected = "2026-11-28"
        let prior = TodayView.lastScoredRecoveryDay(
            days: days, selectedDayKey: selected, isToday: true,
            todayScored: true, isCalibrating: false)
        XCTAssertNil(prior)
        XCTAssertEqual(LiquidTodayView.resolveReadiness(
            days: days, selectedDayKey: selected, carriedDayKey: prior?.day),
                       ReadinessEngine.evaluate(days: days, today: selected))
    }

    func testReviewKeepsItsWorkoutWhenDetectionReplacesOrClearsTheCard() throws {
        let end = Int(Date().timeIntervalSince1970) - 60
        var candidate: DetectedWorkout? = DetectedWorkout(
            startSec: end - 1200, endSec: end, avgBpm: 140, peakBpm: 160, durationMin: 20)
        let review = try XCTUnwrap(AutoWorkoutCard.Review(
            candidate: try XCTUnwrap(candidate), prediction: nil))
        candidate = DetectedWorkout(startSec: end - 3600, endSec: end - 1800,
                                    avgBpm: 130, peakBpm: 150, durationMin: 30)
        XCTAssertNotEqual(review.candidate, candidate)
        candidate = nil
        XCTAssertEqual(review.draft.startTs, end - 1200)
        XCTAssertEqual(review.draft.endTs, end)
        XCTAssertEqual(review.draft.sport, "Other")
        XCTAssertEqual(review.draft.source, "manual")
        XCTAssertEqual(review.candidate.startSec, review.draft.startTs)
        XCTAssertEqual(review.candidate.endSec, review.draft.endTs)
    }
}
