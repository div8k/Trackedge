import Foundation
#if canImport(XCTest)
import XCTest
#else
import Testing
#endif
@testable import Trackedge

final class CalibrationTests: GestureTestBase {
  func pad(_ id: UInt64, _ builtIn: Bool = false) -> PadIdentity {
    PadIdentity(id: id, builtIn: builtIn, family: nil, width: nil, height: nil)
  }
  func point(_ x: Float, _ y: Float, size: Float = 1) -> TouchPoint {
    TouchPoint(id: 1, x: x, y: y, size: size, majorAxis: 3)
  }
  func testInvalidNumbersReturnDefaults() {
    for v: Float in [.nan, .infinity, -.infinity, -1, 0] {
      let p = CalibrationProfile(palmSizeThreshold: v, palmAxisThreshold: v, edgeWidth: v,
        activeYMin: v, activeYMax: v, stepDistance: v, tapMaxMove: v, doubleTapWindowMs: Double(v))
      XCTAssertEqual(p.bounded(), CalibrationProfile())
    }
  }
  func testClampAndIntersect() {
    let p = CalibrationProfile(palmSizeThreshold: 999, palmAxisThreshold: 999, edgeWidth: 2,
      activeYMin: 0.5, activeYMax: 0.85, stepDistance: 0.001, tapMaxMove: 1, doubleTapWindowMs: 999)
    var base = GestureThresholds()
    base.activeArea = .bottomQuarter
    let t = p.applying(to: base)
    XCTAssertEqual(t.activeYMin, 0.14)
    XCTAssertEqual(t.palmSizeThreshold, 2.2)
    XCTAssertEqual(t.palmAxisThreshold, 14)
    XCTAssertEqual(t.edgeWidth, 0.12)
    XCTAssertEqual(t.stepDistance, 0.015)
    XCTAssertEqual(t.tapMaxMove, 0.04)
    XCTAssertEqual(t.doubleTapWindowMs, 450)
  }
  func testStorageLimitAndDeviceIsolation() {
    var store = CalibrationProfiles()
    for i in 1...17 { store[pad(UInt64(i))] = CalibrationProfile(edgeWidth: 0.09) }
    XCTAssertEqual(store.count, 16)
    XCTAssertEqual(store[pad(1)], nil)
    store = CalibrationProfiles(store.data)
    XCTAssertEqual(store[pad(2)]?.edgeWidth, 0.09)
    XCTAssertEqual(store[pad(2, true)], nil)
    XCTAssertEqual(pad(0).key == pad(0, true).key, false)
    store[pad(2)] = nil
    XCTAssertEqual(store.count, 15)
    XCTAssertEqual(store[pad(2)], nil)
  }
  func testCorruptProfileStore() throws {
    var store = CalibrationProfiles()
    store[pad(1)] = CalibrationProfile()
    var obj = try JSONSerialization.jsonObject(with: store.data!) as! [String: Any]
    let entries = obj["entries"] as! [[String: Any]]
    obj["version"] = 2
    XCTAssertEqual(CalibrationProfiles(try JSONSerialization.data(withJSONObject: obj)).count, 0)
    obj["version"] = 1
    obj["entries"] = Array(repeating: entries[0], count: 17)
    XCTAssertEqual(CalibrationProfiles(try JSONSerialization.data(withJSONObject: obj)).count, 0)
    obj["entries"] = [["key": pad(1).key, "profile": ["stepDistance": -42]]]
    XCTAssertEqual(CalibrationProfiles(try JSONSerialization.data(withJSONObject: obj)).count, 0)
    XCTAssertEqual(CalibrationProfiles(Data(repeating: 1, count: 20000)).count, 0)
  }
  func testAllFourStepsAndCornerMismatch() {
    var r = CalibrationRun()
    r.start(at: 0)
    r.consume([point(0.4, 0.4, size: 2)], at: 1)
    r.finishPalms(at: 2.9)
    XCTAssertEqual(r.step, .palms)
    r.finishPalms(at: 3)
    r.consume([], at: 3.1)
    r.consume([point(0.04, 0.4)], at: 4)
    r.consume([], at: 4.1)
    XCTAssertEqual(r.step, .edges)
    r.consume([point(0.93, 0.6)], at: 5)
    r.consume([], at: 5.1)
    XCTAssertEqual(r.step, .slide)
    r.consume([point(0.5, 0.3)], at: 6)
    r.consume([point(0.5, 0.7)], at: 6.2)
    r.consume([], at: 6.3)
    XCTAssertEqual(r.step, .taps)
    for (n,x) in [(7.0, Float(0)), (7.2, 1)] {
      r.consume([point(x, 0)], at: n)
      r.consume([], at: n + 0.04)
    }
    XCTAssertEqual(r.step, .taps)
    r.consume([point(1, 0)], at: 7.4)
    r.consume([], at: 7.45)
    XCTAssertEqual(r.step, .summary)
    XCTAssertEqual(r.profile.palmSizeThreshold, 1.8)
    XCTAssertEqual(r.profile.edgeWidth > 0.08, true)
    XCTAssertEqual(r.profile == r.profile.bounded(), true)
  }
  func testSwitchPadThresholds() {
    let s = Session()
    s.queue.sync {
      s.enabled = true
      s.calibrated[1] = CalibrationProfile(edgeWidth: 0.12).applying(to: s.defaults)
    }
    let p = point(0.10, 0.4)
    func send(_ id: UInt, _ points: [TouchPoint]) {
      s.receive(0, id, ProcessInfo.processInfo.systemUptime, points, [])
    }
    send(1, [p])
    s.queue.sync { XCTAssertEqual(s.engine.thresholds.edgeWidth, 0.12) }
    send(1, [])
    send(2, [p])
    s.queue.sync {
      XCTAssertEqual(s.engine.thresholds.edgeWidth, 0.06)
      XCTAssertEqual(s.engine.state, .spent)
    }
  }
  func testModelIgnoresOtherPadAndLateFrames() async {
    await MainActor.run {
      let m = CalibrationModel(pads: [1: pad(1), 2: pad(2)], profiles: .init(), prefs: .init())
      m.begin()
      m.receive(2, ProcessInfo.processInfo.systemUptime, [point(0, 0.5)])
      XCTAssertEqual(m.selected, 1)
      m.discard()
      m.receive(1, ProcessInfo.processInfo.systemUptime, [point(0.3, 0.5)])
      XCTAssertEqual(m.run.step, .ready)
      XCTAssertEqual(m.down.isEmpty, true)
    }
  }
  func testEdgeCaptureMatchesRuntimeBounds() {
    var r = CalibrationRun()
    r.start(at: 0)
    r.finishPalms(at: 3)
    for (i,x) in [Float(0.13),0.87,0.12,0.88].enumerated() {
      r.consume([point(x, 0.4)], at: 4 + Double(i))
      r.consume([], at: 4.1 + Double(i))
      XCTAssertEqual(r.left, i >= 2)
      XCTAssertEqual(r.right, i == 3)
    }
    var g = GestureStateMachine()
    g.thresholds = r.profile.applying(to: g.thresholds)
    XCTAssertEqual(g.zone(point(0.12, 0.4)), .leftEdge)
    XCTAssertEqual(g.zone(point(0.88, 0.4)), .rightEdge)
  }
}

#if !canImport(XCTest)
@Test func testEdgeCaptureMatchesRuntimeBounds() { CalibrationTests().testEdgeCaptureMatchesRuntimeBounds() }
@Test func testInvalidNumbersReturnDefaults() { CalibrationTests().testInvalidNumbersReturnDefaults() }
@Test func testClampAndIntersect() { CalibrationTests().testClampAndIntersect() }
@Test func testStorageLimitAndDeviceIsolation() { CalibrationTests().testStorageLimitAndDeviceIsolation() }
@Test func testCorruptProfileStore() throws { try CalibrationTests().testCorruptProfileStore() }
@Test func testAllFourStepsAndCornerMismatch() { CalibrationTests().testAllFourStepsAndCornerMismatch() }
@Test func testSwitchPadThresholds() { CalibrationTests().testSwitchPadThresholds() }
@Test func testModelIgnoresOtherPadAndLateFrames() async { await CalibrationTests().testModelIgnoresOtherPadAndLateFrames() }
#endif
