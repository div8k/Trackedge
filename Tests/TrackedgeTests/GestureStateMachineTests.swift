import XCTest

@testable import Trackedge

final class GestureStateMachineTests: XCTestCase {
  var g = GestureStateMachine()
  @discardableResult func f(
    _ n: Double, _ x: Float? = nil, _ y: Float = 0.3, count: Int = 1, size: Float = 1,
    guarded: Bool = true, fine: Bool = false
  ) -> [GestureOutput] {
    g.process(
      TouchFrame(
        timestamp: n,
        touches: x.map {
          Array(repeating: TouchPoint(id: 1, x: $0, y: y, size: size, majorAxis: 2), count: count)
        } ?? [], modifierGuardSatisfied: guarded, fineControlHeld: fine))
  }
  func slide() {
    f(0, 1)
    XCTAssertEqual(f(0.05, 1, 0.35), [.startSlide(zone: .rightEdge)])
  }
  func testRightEdgeVerticalSlideUpAndDownEmitsSteps() {
    slide()
    XCTAssertEqual(f(0.1, 1, 0.39), [.step(zone: .rightEdge, delta: 1, fine: false)])
    XCTAssertEqual(f(0.2, 1, 0.34), [.step(zone: .rightEdge, delta: -1, fine: false)])
  }
  func testLeftEdgeFineControlShiftOptionAndPreciseToggle() {
    f(0, 0)
    f(0.1, 0, 0.35)
    let s = GestureOutput.step(zone: .leftEdge, delta: 1, fine: true)
    XCTAssertEqual(f(0.2, 0, 0.39, fine: true), [s])
    g.thresholds.preciseSliding = true
    XCTAssertEqual(f(0.3, 0, 0.42), [s])
  }
  func testCenterToEdgeDragNeverTriggersSlide() {
    f(0, 0.5)
    f(0.1, 1)
    XCTAssertEqual(g.state, .spent)
  }
  func testInwardOffAxisDragFromEdgeCancelsToSpent() {
    f(0, 1)
    f(0.1, 0.9)
    XCTAssertEqual(g.state, .spent)
  }
  func testTwoFingerScrollNearEdgeImmediatelyEntersSpent() {
    f(0, 1, count: 2)
    f(0.1, 1)
    XCTAssertEqual(g.state, .spent)
    f(0.2)
    XCTAssertEqual(g.state, .idle)
  }
  func testSecondFingerAddedMidSlideEmitsEndSlideAndSpent() {
    slide()
    XCTAssertEqual(f(0.1, 1, count: 2), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testLargePalmContactRejectedImmediately() {
    f(0, 1, size: 3)
    XCTAssertEqual(g.state, .spent)
  }
  func testBriefLiftWithin180msGraceResumesSlideWithoutJump() {
    slide()
    f(0.1)
    XCTAssertEqual(f(0.25, 1, 0.6), [])
    XCTAssertEqual(f(0.26, 1, 0.61), [])
    XCTAssertNotNil(g.slide)
  }
  func testLiftLongerThan180msEmitsEndSlideAndIdle() {
    slide()
    f(0.1)
    XCTAssertEqual(f(0.29), [.endSlide])
    XCTAssertEqual(g.state, .idle)
  }
  func testActiveAreaBottomHalfIgnoresUpperEdgeTouches() {
    g.thresholds.activeArea = .bottomHalf
    f(0, 1, 0.6)
    XCTAssertEqual(g.state, .spent)
  }
  func testModifierGuardBlocksWhenNotHeldAndAllowsWhenHeld() {
    f(0, 1, guarded: false)
    XCTAssertEqual(g.state, .idle)
    slide()
  }
  func testCornerDoubleTapWithin320msFiresOnce() {
    f(0, 0, 1)
    f(0.05)
    f(0.2, 0, 1)
    XCTAssertEqual(f(0.3), [.doubleTap(zone: .topLeftCorner)])
    XCTAssertEqual(f(0.31), [])
  }
  func testCornerDoubleTapSlowerThan320msDoesNotFire() {
    f(0, 0, 1)
    f(0.05)
    f(0.5, 0, 1)
    XCTAssertEqual(f(0.55), [])
  }
  func testCornerDoubleTapExcessiveDriftDoesNotFire() {
    f(0, 0, 1)
    f(0.02, 0.05, 1)
    f(0.05)
    f(0.2, 0, 1)
    XCTAssertEqual(f(0.25), [])
  }
  func testBottomEdgeHorizontalSwipeFiresOnceAndEntersSpent() {
    f(0, 0.2, 0)
    XCTAssertEqual(f(0.1, 0.4, 0), [.swipe(zone: .bottomEdge, direction: 1)])
    XCTAssertEqual(f(0.2, 0.7, 0), [])
    XCTAssertEqual(g.state, .spent)
  }
  func testReset() {
    slide()
    XCTAssertEqual(g.forceReset(), [.endSlide])
    XCTAssertEqual(g.forceReset(), [])
  }
  func testBottomTap() {
    g.thresholds.bottomDoubleTapPlay = true
    f(0, 0.4, 0)
    f(0.1)
    f(0.2, 0.4, 0)
    XCTAssertEqual(f(0.3), [.doubleTap(zone: .bottomEdge)])
  }
  func testNoBacklight() {
    g.thresholds.topEdgeEnabled = false
    f(0, 0.4, 1)
    XCTAssertEqual(g.state, .spent)
  }
  func testKeyboardSlide() {
    f(0, 0.4, 1)
    XCTAssertEqual(f(0.05, 0.45, 1), [.startSlide(zone: .topEdge)])
    XCTAssertEqual(f(0.1, 0.41, 1), [.step(zone: .topEdge, delta: -1, fine: false)])
  }
  func testPalmClearsTap() {
    f(0, 1, 1)
    f(0.04)
    f(0.1, 1, 1, size: 4)
    f(0.15)
    f(0.2, 1, 1)
    XCTAssertEqual(f(0.24), [])
  }
  func testOtherCorner() {
    f(0, 1, 1)
    f(0.04)
    f(0.1, 0, 0)
    XCTAssertEqual(f(0.14), [])
  }
  func testReverseSwipe() {
    f(0, 0.8, 0)
    XCTAssertEqual(f(0.1, 0.6, 0), [.swipe(zone: .bottomEdge, direction: -1)])
  }
  func testHoldTooLong() {
    f(0, 0, 0)
    f(0.23)
    f(0.25, 0, 0)
    XCTAssertEqual(f(0.3), [])
  }
  func testStress() {
    for _ in 0..<10000 {
      slide()
      f(0.1, 1, count: 2)
      f(0.2)
      XCTAssertEqual(g.state, .idle)
    }
  }
}
