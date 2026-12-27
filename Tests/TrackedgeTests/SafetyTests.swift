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
  func testCorruptPreferencesFailClosed() {
    XCTAssertEqual(Preferences.restored(nil), Preferences())
    XCTAssertEqual(Preferences.restored(Data()), nil)
    XCTAssertEqual(Preferences.restored("invalid"), nil)
    XCTAssertEqual(Preferences.restored(Data("{}".utf8)), nil)
    var p = Preferences()
    p.corners[0].shortcut = .init(keyCode: 256, modifiersRawValue: 0)
    XCTAssertEqual(Preferences.restored(try? JSONEncoder().encode(p)), nil)
  }
  func testApprovalBindsExactKeyAndCorner() {
    let shortcut = RecordedShortcut(keyCode: 12, modifiersRawValue: 0)
    var approvals = SessionApprovals()
    let binding = CornerBinding.custom(shortcut)
    XCTAssertEqual(approvals.allows(binding, at: 0), false)
    approvals.approve(binding, at: 0)
    XCTAssertEqual(approvals.allows(binding, at: 0), true)
    XCTAssertEqual(approvals.allows(binding, at: 1), false)
    var prefs = Preferences()
    prefs.corners[0] = Corner(action: .custom,
      shortcut: .init(keyCode: 49, modifiersRawValue: 0), label: "Q")
    approvals.reconcile(prefs)
    XCTAssertEqual(approvals.allows(binding, at: 0), false)
    XCTAssertEqual(SessionApprovals().allows(binding, at: 0), false)
  }
  func testFocusChangeInvalidatesApproval() {
    var prefs = Preferences()
    prefs.corners[1].action = .focus
    var approvals = SessionApprovals()
    let binding = CornerBinding.focus(Data(prefs.focus.utf8))
    approvals.approve(binding, at: 1)
    approvals.reconcile(prefs)
    XCTAssertEqual(approvals.allows(binding, at: 1), true)
    prefs.focus = "Other workflow"
    approvals.reconcile(prefs)
    XCTAssertEqual(approvals.allows(binding, at: 1), false)
    for name in ["", "  ", "--help", " --input-path", "test\n", "a\0b"] {
      prefs.focus = name
      XCTAssertEqual(prefs.validFocus, false)
    }
  }
  func testWelcomeRecordedOnlyAfterDisplay() {
    let name = UUID().uuidString, d = UserDefaults(suiteName: name)!
    defer { d.removePersistentDomain(forName: name) }
    var progress = OnboardingProgress(defaults: d)
    XCTAssertEqual(OnboardingProgress(defaults: d).welcomed, false)
    progress.didShowWelcome()
    XCTAssertEqual(OnboardingProgress(defaults: d).welcomed, true)
  }
  func testSlideConfirmationNeedsDispatchAndSurvivesRelaunch() {
    let name = UUID().uuidString, d = UserDefaults(suiteName: name)!
    defer { d.removePersistentDomain(forName: name) }
    var p = OnboardingProgress(defaults: d)
    XCTAssertEqual(p.confirmStep(dispatched: false), false)
    XCTAssertEqual(p.offerTips, true)
    p.dismissTips()
    XCTAssertEqual(OnboardingProgress(defaults: d).offerTips, false)
    XCTAssertEqual(p.confirmStep(dispatched: true), true)
    var second = OnboardingProgress(defaults: d)
    XCTAssertEqual(second.confirmStep(dispatched: true), false)
  }
  func testApplicationsPathBoundary() {
    for path in ["/Applications/", "/Users/test/Applications/", "/Applications-old/", "/Volumes/Setup/", "/tmp/"] {
      let p = OnboardingProgress(bundle: URL(fileURLWithPath: path + "Trackedge.app"),
        home: URL(fileURLWithPath: "/Users/test"))
      XCTAssertEqual(p.inApplications, path.hasSuffix("/Applications/"))
    }
  }
  func testPermissionByVersion() {
    for (major, minor, pane) in [(13,0,ControlPermission.accessibility), (26,5,.accessibility),
                                 (27,0,.deviceControl), (27,2,.deviceControl), (27,3,.override)] {
      XCTAssertEqual(ControlPermission(.init(majorVersion: major, minorVersion: minor, patchVersion: 0)), pane)
    }
  }
  func testGuideUsesActualPreferences() {
    var p = Preferences()
    p.swapSides = true
    p.modifierGuard = 2
    p.activeArea = .bottomQuarter
    let text = OnboardingProgress.instruction(p)
    XCTAssertEqual(text.contains("Left for volume") && text.contains("Option") && text.contains("corner"), true)
  }
  func testIgnoredTrackpadNeedsOwnLift() {
    let s = Session()
    s.queue.sync { s.enabled = true }
    func point(_ id: UInt, _ x: Float?) {
      let points = x.map { [TouchPoint(id: 1, x: $0, y: 0.3, size: 1, majorAxis: 1)] } ?? []
      s.receive(0, id, ProcessInfo.processInfo.systemUptime, points, [])
    }
    point(1, 0.5); point(2, 0.5); point(1, nil); point(2, 1)
    s.queue.sync { XCTAssertEqual(s.owner, nil) }
    point(2, nil); point(2, 1)
    s.queue.sync { XCTAssertEqual(s.owner, 2) }
  }
  func testSpentGateCannotCrossLift() {
    let gate = ContactGate()
    let old = gate.ticket(lift: false)!
    gate.markSpent(old)
    XCTAssertEqual(gate.ticket(lift: false), nil)
    XCTAssertNotNil(gate.ticket(lift: true))
    gate.markSpent(old)
    XCTAssertNotNil(gate.ticket(lift: false))
  }
  func testInvalidPrimaryKeysAndOversizeName() {
    for code: UInt16 in [53, 54, 57, 63, 127, 128] {
      XCTAssertEqual(RecordedShortcut(keyCode: code, modifiersRawValue: 0).valid, false)
    }
    XCTAssertEqual(RecordedShortcut(keyCode: 103, modifiersRawValue: 0).valid, true)
    var p = Preferences()
    p.focus = String(repeating: "é", count: 257)
    XCTAssertEqual(p.validSettings, false)
  }
  func testGuardRequiresCorroborationForBrowserOrAudio() {
    let browser: Set<String> = ["com.apple.Safari"]
    XCTAssertEqual(SystemController.likelyPlayer(apps: browser, audioRunning: false), false)
    XCTAssertEqual(SystemController.likelyPlayer(apps: [], audioRunning: true), false)
    XCTAssertEqual(SystemController.likelyPlayer(apps: browser, audioRunning: true), true)
  }
  func testHeldContactCannotRearmAfterReset() {
    let s = Session()
    s.queue.sync { s.enabled = true }
    func send(_ y: Float?) {
      let points = y.map { [TouchPoint(id: 7, x: 1, y: $0, size: 1, majorAxis: 1)] } ?? []
      s.receive(0, 1, ProcessInfo.processInfo.systemUptime, points, [])
    }
    send(0.3); send(0.4)
    s.queue.sync { s.invalidateContact() }
    send(0.45); send(0.55)
    s.queue.sync { XCTAssertEqual(s.engine.state, .idle) }
    send(nil); send(0.3); send(0.4)
    s.queue.sync { XCTAssertNotNil(s.engine.slide); s.clear() }
  }
  func testIdleGateAndGraceTransitions() {
    var transitions = [Bool]()
    let s = Session()
    s.queue.sync {
      s.enabled = true
      s.hold = true
      s.holdChanged = { _, active in transitions.append(active) }
    }
    for y: Float? in [0.3, 0.4, 0.45, nil, 0.45, 0.5, nil] {
      let points = y.map { [TouchPoint(id: 1, x: 1, y: $0, size: 1, majorAxis: 1)] } ?? []
      s.receive(0, 1, ProcessInfo.processInfo.systemUptime, points, [])
    }
    s.queue.sync {
      XCTAssertEqual(transitions, [true, false, true, false])
      s.invalidateContact()
      XCTAssertEqual(s.ignoredUntilLift.isEmpty, true)
    }
  }
  func testManualAssignmentGuide() {
    var p = Preferences()
    p.assign(.volume, to: .left)
    p.assign(.brightness, to: .right)
    XCTAssertEqual(OnboardingProgress.instruction(p).contains("Left for volume"), true)
    p.swapSides = true
    XCTAssertEqual(OnboardingProgress.instruction(p).contains("Right for volume"), true)
    p.assign(.media, to: .left)
    XCTAssertEqual(OnboardingProgress.instruction(p).contains("right edge"), true)
  }
  func testRepeatedEmptyFramesAreInert() {
    let gate = ContactGate()
    XCTAssertNotNil(gate.ticket(lift: true))
    XCTAssertEqual(gate.ticket(lift: true), nil)
    XCTAssertNotNil(gate.ticket(lift: false))
    XCTAssertNotNil(gate.ticket(lift: true))
  }
}

#if !canImport(XCTest)
@Test func testHeldContactCannotRearmAfterReset() { SafetyTests().testHeldContactCannotRearmAfterReset() }
@Test func testIdleGateAndGraceTransitions() { SafetyTests().testIdleGateAndGraceTransitions() }
@Test func testManualAssignmentGuide() { SafetyTests().testManualAssignmentGuide() }
@Test func testRepeatedEmptyFramesAreInert() { SafetyTests().testRepeatedEmptyFramesAreInert() }
@Test func testIgnoredTrackpadNeedsOwnLift() { SafetyTests().testIgnoredTrackpadNeedsOwnLift() }
@Test func testSpentGateCannotCrossLift() { SafetyTests().testSpentGateCannotCrossLift() }
@Test func testInvalidPrimaryKeysAndOversizeName() { SafetyTests().testInvalidPrimaryKeysAndOversizeName() }
@Test func testGuardRequiresCorroborationForBrowserOrAudio() { SafetyTests().testGuardRequiresCorroborationForBrowserOrAudio() }
@Test func testWelcomeRecordedOnlyAfterDisplay() { SafetyTests().testWelcomeRecordedOnlyAfterDisplay() }
@Test func testSlideConfirmationNeedsDispatchAndSurvivesRelaunch() { SafetyTests().testSlideConfirmationNeedsDispatchAndSurvivesRelaunch() }
@Test func testApplicationsPathBoundary() { SafetyTests().testApplicationsPathBoundary() }
@Test func testPermissionByVersion() { SafetyTests().testPermissionByVersion() }
@Test func testGuideUsesActualPreferences() { SafetyTests().testGuideUsesActualPreferences() }
@Test func testTapPairCannotCrossDevices() { SafetyTests().testTapPairCannotCrossDevices() }
// Standalone Command Line Tools ship Swift Testing without XCTest.
@Test func testSettingsBoundary() { SafetyTests().testSettingsBoundary() }
@Test func testStaleEpochAndLiftCannotHoldPointer() { SafetyTests().testStaleEpochAndLiftCannotHoldPointer() }
@Test func testDeadlineAndWatchdog() { SafetyTests().testDeadlineAndWatchdog() }
@Test func testCorruptPreferencesFailClosed() { SafetyTests().testCorruptPreferencesFailClosed() }
@Test func testApprovalBindsExactKeyAndCorner() { SafetyTests().testApprovalBindsExactKeyAndCorner() }
@Test func testFocusChangeInvalidatesApproval() { SafetyTests().testFocusChangeInvalidatesApproval() }
#endif
