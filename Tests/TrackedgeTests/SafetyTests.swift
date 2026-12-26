import Foundation
#if canImport(XCTest)
import XCTest
#else
import Testing
#endif
@testable import Trackedge

final class SafetyTests: GestureTestBase {
  func testSettingsBoundary() {
    var p = Preferences()
    XCTAssertEqual(p.validSettings, true)
    p.edgeWidth = 0.85
    XCTAssertEqual(p.validSettings, false)
    p.focus = "--help"
    XCTAssertEqual(p.validFocus, false)
    p.focus = "Toggle Focus"
    XCTAssertEqual(p.validFocus, true)
    XCTAssertEqual(RecordedShortcut(keyCode: 53, modifiersRawValue: 0).valid, false)
    XCTAssertEqual(RecordedShortcut(keyCode: 12, modifiersRawValue: .max).valid, false)
  }

  func testStaleEpochAndLiftCannotHoldPointer() {
    let s = Session()
    s.queue.sync {
      s.generation = 2
      s.enabled = true
      s.hold = true
    }
    func send(_ epoch: Int, _ y: Float?) {
      let points = y.map { [TouchPoint(id: 1, x: 1, y: $0, size: 1, majorAxis: 1)] } ?? []
      s.receive(epoch, 1, ProcessInfo.processInfo.systemUptime, points, [])
      s.queue.sync {}
    }
    send(1, 0.3)
    send(1, 0.4)
    XCTAssertEqual(s.safety.pointer.suppress, false)
    send(2, 0.3)
    send(2, 0.4)
    XCTAssertEqual(s.safety.pointer.suppress, true)
    send(2, nil)
    XCTAssertEqual(s.safety.pointer.suppress, false)
    s.queue.sync { s.clear() }
  }

  func testTapPairCannotCrossDevices() {
    let s = Session()
    var fired = false
    s.queue.sync {
      s.enabled = true
      s.deliver = { events, _, _, _ in
        if events.contains(.doubleTap(zone: .topLeftCorner)) { fired = true }
      }
    }
    let tap = TouchPoint(id: 1, x: 0, y: 1, size: 1, majorAxis: 2)
    for device in [UInt(1), UInt(2)] {
      s.receive(0, device, ProcessInfo.processInfo.systemUptime, [tap], [])
      s.receive(0, device, ProcessInfo.processInfo.systemUptime, [], [])
    }
    s.queue.sync { XCTAssertEqual(fired, false) }
  }

  func testDeadlineAndWatchdog() {
    let safety = SafetyWatchdog()
    defer { safety.stop() }
    let signal = DispatchSemaphore(value: 0)
    safety.expired = { _ in signal.signal() }
    let now = ProcessInfo.processInfo.systemUptime
    var slide = SlideContext(zone: .rightEdge, fingerId: 1, accumulator: 0,
      lastPos: .zero, lastMoveTime: now)
    safety.update(slide, frame: now, hold: true)
    XCTAssertEqual(safety.pointer.suppress, true)
    Thread.sleep(forTimeInterval: 0.251)
    XCTAssertEqual(safety.pointer.suppress, false)
    XCTAssertEqual(signal.wait(timeout: .now() + 1), .success)
    safety.stop()
    slide.lastMoveTime = now - 9
    safety.update(slide, frame: ProcessInfo.processInfo.systemUptime, hold: true)
    XCTAssertEqual(safety.pointer.suppress, false)
  }
}

#if !canImport(XCTest)
@Test func testTapPairCannotCrossDevices() { SafetyTests().testTapPairCannotCrossDevices() }
// Standalone Command Line Tools ship Swift Testing without XCTest.
@Test func testSettingsBoundary() { SafetyTests().testSettingsBoundary() }
@Test func testStaleEpochAndLiftCannotHoldPointer() { SafetyTests().testStaleEpochAndLiftCannotHoldPointer() }
@Test func testDeadlineAndWatchdog() { SafetyTests().testDeadlineAndWatchdog() }
#endif
