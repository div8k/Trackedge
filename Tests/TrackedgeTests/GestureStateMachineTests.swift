#if canImport(XCTest)
import XCTest
typealias GestureTestBase = XCTestCase
#else
import Testing
import Foundation
class GestureTestBase {}
func XCTAssertEqual<T: Equatable>(_ lhs: T, _ rhs: T, source: SourceLocation = #_sourceLocation) {
  #expect(lhs == rhs, sourceLocation: source)
}
func XCTAssertNotNil<T>(_ value: T?, source: SourceLocation = #_sourceLocation) {
  #expect(value != nil, sourceLocation: source)
}
#endif

@testable import Trackedge

final class GestureStateMachineTests: GestureTestBase {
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
  func testSlideLeavingStripEndsAndCannotRearm() {
    slide()
    XCTAssertEqual(f(0.07, 0.5, 0.52), [.endSlide])
    XCTAssertEqual(g.state, .spent)
    XCTAssertEqual(f(0.09, 1, 0.60), [])
    XCTAssertEqual(g.state, .spent)
  }
  func testCandidateDiagonalExitNeverLocks() {
    f(0, 0.96)
    XCTAssertEqual(f(0.05, 0.91, 0.40), [])
    XCTAssertEqual(g.state, .spent)
  }
  func testGuardedCenterCannotArmMidDrag() {
    f(0, 0.5, guarded: false)
    f(0.01, 1)
    XCTAssertEqual(f(0.05, 1, 0.4), [])
    XCTAssertEqual(g.state, .spent)
  }
  func testGuardReleasedAtTapLiftCancelsPair() {
    f(0, 0, 1)
    f(0.04)
    f(0.1, 0, 1)
    XCTAssertEqual(f(0.15, guarded: false), [])
  }
  func testExpiredGraceClassifiesFirstCenterFrame() {
    slide()
    f(0.1)
    XCTAssertEqual(f(0.30, 0.5), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testNewIdentifierReanchorsWithinGrace() {
    slide()
    f(0.1)
    let p = TouchPoint(id: 9, x: 1, y: 0.65, size: 1, majorAxis: 2)
    XCTAssertEqual(g.process(.init(timestamp: 0.2, touches: [p],
      modifierGuardSatisfied: true, fineControlHeld: false)), [])
    XCTAssertEqual(g.slide?.fingerId, 9)
    XCTAssertEqual(g.slide?.lastPos.y, CGFloat(p.y))
  }
  func testSwipeClearsPendingPlay() {
    g.thresholds.bottomDoubleTapPlay = true
    f(0, 0.4, 0)
    f(0.02)
    f(0.05, 0.4, 0)
    XCTAssertEqual(f(0.1, 0.6, 0), [.swipe(zone: .bottomEdge, direction: 1)])
    f(0.12)
    f(0.16, 0.4, 0)
    XCTAssertEqual(f(0.2), [])
  }
  func testCornerOutAndBackCannotTapOrSlide() {
    g.thresholds.edgeWidth = 0.12
    f(0, 0.1, 0.1)
    XCTAssertEqual(f(0.04, 0.1, 0.5), [])
    f(0.06, 0.1, 0.1)
    f(0.08)
    f(0.13, 0.1, 0.1)
    XCTAssertEqual(f(0.17), [])
  }
  func testBadContactMetricsCancel() {
    slide()
    XCTAssertEqual(f(0.1, 1, 0.4, size: .nan), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testStaleSlideCannotEmitAfterGap() {
    slide()
    XCTAssertEqual(f(0.31, 1, 0.46), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testStaleCandidateCannotStartSlide() {
    f(0, 1, 0.30)
    XCTAssertEqual(f(0.4, 1, 0.45), [])
    XCTAssertEqual(g.state, .spent)
  }
  func testStaleCandidateCannotSwipe() {
    f(0, 0.25, 0)
    XCTAssertEqual(f(0.25, 0.60, 0), [])
    XCTAssertEqual(g.state, .spent)
  }
  func testExactGraceRemainsEligible() {
    slide()
    f(0.086)
    XCTAssertEqual(f(0.266, 1, 0.40), [])
    XCTAssertNotNil(g.slide)
  }
  func testBackwardsTimeInvalidatesPair() {
    f(1, 0, 1)
    f(1.04)
    f(0.5, 0, 1)
    XCTAssertEqual(f(0.54), [])
  }
  func testInvalidTimeReleasesSlide() {
    slide()
    XCTAssertEqual(f(.nan, 1, 0.45), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testStuckFingerWithFreshFrames() {
    slide()
    for i in 1...79 { f(0.05 + Double(i) / 10, 1, 0.35) }
    XCTAssertEqual(f(8.06, 1, 0.35), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testExtremeLegalWidthsPreserveCorners() {
    for w: Float in [0.03, 0.12] {
      g.thresholds.edgeWidth = w
      XCTAssertEqual(g.zone(.init(id: 1, x: w, y: 0.14, size: 1, majorAxis: 2)), .bottomLeftCorner)
      XCTAssertEqual(g.zone(.init(id: 1, x: w, y: 0.15, size: 1, majorAxis: 2)), .leftEdge)
    }
  }
  func testJitterCannotRenewHold() {
    slide()
    for i in 1...79 {
      f(0.05 + Double(i) / 10, 1, i.isMultiple(of: 2) ? 0.350 : 0.353)
    }
    XCTAssertEqual(f(8.06, 1, 0.35), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testNegativeContactReleasesSlide() {
    slide()
    XCTAssertEqual(f(0.1, 1, 0.4, size: -1), [.endSlide])
    XCTAssertEqual(g.state, .spent)
  }
  func testNewIdentifierDoesNotInheritPartialStep() {
    slide()
    f(0.1, 1, 0.38)
    f(0.12)
    for (time, y) in [(0.15, Float(0.4)), (0.17, 0.41)] {
      let p = TouchPoint(id: 8, x: 1, y: y, size: 1, majorAxis: 2)
      XCTAssertEqual(g.process(.init(timestamp: time, touches: [p],
        modifierGuardSatisfied: true, fineControlHeld: false)), [])
    }
  }
  func testEveryEnabledEdgeSubset() {
    let points: [(Float,Float)] = [(0,0.35),(1,0.35),(0.5,1),(0.5,0)]
    for mask in 0..<16 {
      var prefs = Preferences()
      for (i,edge) in Edge.allCases.enumerated() {
        prefs.assign(mask & (1 << i) != 0 ? .volume : .off, to: edge)
      }
      g.thresholds = prefs.thresholds(false)
      for (i, edge) in Edge.allCases.enumerated() {
        let p = TouchPoint(id: 1, x: points[i].0, y: points[i].1, size: 1, majorAxis: 2)
        XCTAssertEqual(g.zone(p), mask & (1 << i) != 0 ? edge.zone : nil)
      }
    }
  }
  func testVerticalMediaAndHorizontalVolume() {
    var prefs = Preferences()
    prefs.assign(.media, to: .left)
    prefs.assign(.volume, to: .bottom)
    prefs.bottomDoubleTapPlay = true
    g.thresholds = prefs.thresholds(false)
    f(0, 0, 0.3)
    XCTAssertEqual(f(0.08, 0, 0.5), [.swipe(zone: .leftEdge, direction: 1)])
    f(0.1)
    f(0.2, 0, 0.3); f(0.25); f(0.30, 0, 0.3)
    XCTAssertEqual(f(0.35), [.doubleTap(zone: .leftEdge)])
    f(0.45, 0.4, 0)
    XCTAssertEqual(f(0.5, 0.5, 0), [.startSlide(zone: .bottomEdge)])
    XCTAssertEqual(f(0.55, 0.54, 0), [.step(zone: .bottomEdge, delta: 1, fine: false)])
  }
  func testAssignmentsSurviveSwapAndRestore() {
    var p = Preferences()
    p.swapSides = true
    p.assign(.off, to: .left)
    p.assign(.keyboard, to: .bottom)
    p.assign(.volume, to: .top)
    XCTAssertEqual(p.action(.left, backlight: true), .off)
    XCTAssertEqual(p.action(.right, backlight: true), .brightness)
    XCTAssertEqual(p.action(.bottom, backlight: false), .off)
    XCTAssertEqual(p.action(.top, backlight: false), .volume)
    XCTAssertEqual(Preferences.restored(try? JSONEncoder().encode(p)), p)
    p.swapSides = false
    XCTAssertEqual(p.action(.right, backlight: true), .off)
  }
}

#if !canImport(XCTest)
@Test func testEveryEnabledEdgeSubset() { GestureStateMachineTests().testEveryEnabledEdgeSubset() }
@Test func testVerticalMediaAndHorizontalVolume() { GestureStateMachineTests().testVerticalMediaAndHorizontalVolume() }
@Test func testAssignmentsSurviveSwapAndRestore() { GestureStateMachineTests().testAssignmentsSurviveSwapAndRestore() }
@Test func testJitterCannotRenewHold() { GestureStateMachineTests().testJitterCannotRenewHold() }
@Test func testNegativeContactReleasesSlide() { GestureStateMachineTests().testNegativeContactReleasesSlide() }
@Test func testNewIdentifierDoesNotInheritPartialStep() { GestureStateMachineTests().testNewIdentifierDoesNotInheritPartialStep() }
// Standalone Command Line Tools ship Swift Testing without XCTest.
@Test func testRightEdgeVerticalSlideUpAndDownEmitsSteps() { GestureStateMachineTests().testRightEdgeVerticalSlideUpAndDownEmitsSteps() }
@Test func testLeftEdgeFineControlShiftOptionAndPreciseToggle() { GestureStateMachineTests().testLeftEdgeFineControlShiftOptionAndPreciseToggle() }
@Test func testCenterToEdgeDragNeverTriggersSlide() { GestureStateMachineTests().testCenterToEdgeDragNeverTriggersSlide() }
@Test func testInwardOffAxisDragFromEdgeCancelsToSpent() { GestureStateMachineTests().testInwardOffAxisDragFromEdgeCancelsToSpent() }
@Test func testTwoFingerScrollNearEdgeImmediatelyEntersSpent() { GestureStateMachineTests().testTwoFingerScrollNearEdgeImmediatelyEntersSpent() }
@Test func testSecondFingerAddedMidSlideEmitsEndSlideAndSpent() { GestureStateMachineTests().testSecondFingerAddedMidSlideEmitsEndSlideAndSpent() }
@Test func testLargePalmContactRejectedImmediately() { GestureStateMachineTests().testLargePalmContactRejectedImmediately() }
@Test func testBriefLiftWithin180msGraceResumesSlideWithoutJump() { GestureStateMachineTests().testBriefLiftWithin180msGraceResumesSlideWithoutJump() }
@Test func testLiftLongerThan180msEmitsEndSlideAndIdle() { GestureStateMachineTests().testLiftLongerThan180msEmitsEndSlideAndIdle() }
@Test func testActiveAreaBottomHalfIgnoresUpperEdgeTouches() { GestureStateMachineTests().testActiveAreaBottomHalfIgnoresUpperEdgeTouches() }
@Test func testModifierGuardBlocksWhenNotHeldAndAllowsWhenHeld() { GestureStateMachineTests().testModifierGuardBlocksWhenNotHeldAndAllowsWhenHeld() }
@Test func testCornerDoubleTapWithin320msFiresOnce() { GestureStateMachineTests().testCornerDoubleTapWithin320msFiresOnce() }
@Test func testCornerDoubleTapSlowerThan320msDoesNotFire() { GestureStateMachineTests().testCornerDoubleTapSlowerThan320msDoesNotFire() }
@Test func testCornerDoubleTapExcessiveDriftDoesNotFire() { GestureStateMachineTests().testCornerDoubleTapExcessiveDriftDoesNotFire() }
@Test func testBottomEdgeHorizontalSwipeFiresOnceAndEntersSpent() { GestureStateMachineTests().testBottomEdgeHorizontalSwipeFiresOnceAndEntersSpent() }
@Test func testReset() { GestureStateMachineTests().testReset() }
@Test func testBottomTap() { GestureStateMachineTests().testBottomTap() }
@Test func testNoBacklight() { GestureStateMachineTests().testNoBacklight() }
@Test func testKeyboardSlide() { GestureStateMachineTests().testKeyboardSlide() }
@Test func testPalmClearsTap() { GestureStateMachineTests().testPalmClearsTap() }
@Test func testOtherCorner() { GestureStateMachineTests().testOtherCorner() }
@Test func testReverseSwipe() { GestureStateMachineTests().testReverseSwipe() }
@Test func testHoldTooLong() { GestureStateMachineTests().testHoldTooLong() }
@Test func testStress() { GestureStateMachineTests().testStress() }
@Test func testSlideLeavingStripEndsAndCannotRearm() { GestureStateMachineTests().testSlideLeavingStripEndsAndCannotRearm() }
@Test func testCandidateDiagonalExitNeverLocks() { GestureStateMachineTests().testCandidateDiagonalExitNeverLocks() }
@Test func testGuardedCenterCannotArmMidDrag() { GestureStateMachineTests().testGuardedCenterCannotArmMidDrag() }
@Test func testGuardReleasedAtTapLiftCancelsPair() { GestureStateMachineTests().testGuardReleasedAtTapLiftCancelsPair() }
@Test func testExpiredGraceClassifiesFirstCenterFrame() { GestureStateMachineTests().testExpiredGraceClassifiesFirstCenterFrame() }
@Test func testNewIdentifierReanchorsWithinGrace() { GestureStateMachineTests().testNewIdentifierReanchorsWithinGrace() }
@Test func testSwipeClearsPendingPlay() { GestureStateMachineTests().testSwipeClearsPendingPlay() }
@Test func testCornerOutAndBackCannotTapOrSlide() { GestureStateMachineTests().testCornerOutAndBackCannotTapOrSlide() }
@Test func testBadContactMetricsCancel() { GestureStateMachineTests().testBadContactMetricsCancel() }
@Test func testStaleSlideCannotEmitAfterGap() { GestureStateMachineTests().testStaleSlideCannotEmitAfterGap() }
@Test func testStaleCandidateCannotStartSlide() { GestureStateMachineTests().testStaleCandidateCannotStartSlide() }
@Test func testStaleCandidateCannotSwipe() { GestureStateMachineTests().testStaleCandidateCannotSwipe() }
@Test func testExactGraceRemainsEligible() { GestureStateMachineTests().testExactGraceRemainsEligible() }
@Test func testBackwardsTimeInvalidatesPair() { GestureStateMachineTests().testBackwardsTimeInvalidatesPair() }
@Test func testInvalidTimeReleasesSlide() { GestureStateMachineTests().testInvalidTimeReleasesSlide() }
@Test func testStuckFingerWithFreshFrames() { GestureStateMachineTests().testStuckFingerWithFreshFrames() }
@Test func testExtremeLegalWidthsPreserveCorners() { GestureStateMachineTests().testExtremeLegalWidthsPreserveCorners() }
#endif
