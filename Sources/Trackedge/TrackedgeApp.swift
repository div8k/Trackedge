import SwiftUI

// All recognizer state lives on this queue. Never wait for AppKit here.
final class Session {
  let queue = DispatchQueue(label: "dev.trackedge.gesture", qos: .userInteractive)
  let safety = SafetyWatchdog()
  var engine = GestureStateMachine()
  var enabled = false, hold = false
  var modifier = 0
  var owner: UInt?
  private var lastDevice: UInt?
  var generation = 0
  var deliver: ([GestureOutput], UInt, Int, Double) -> Void = { _, _, _, _ in }
  func clear() {
    safety.stop()
    engine.forceReset()
    owner = nil
    lastDevice = nil
  }
  func receive(_ epoch: Int, _ id: UInt, _ now: Double, _ points: [TouchPoint], _ flags: CGEventFlags) {
    queue.async {
      guard self.enabled, self.generation == epoch else { return }
      if ProcessInfo.processInfo.systemUptime - now >= 0.25 {
        if self.owner == nil || self.owner == id {
          self.clear()
          if !points.isEmpty {
            self.owner = id
            self.lastDevice = id
            _ = self.engine.cancel()
          }
        }
        return
      }
      if let owner = self.owner, owner != id { return }
      guard self.owner != nil || !points.isEmpty else { return }
      // Pending taps survive a lift, but must never span devices.
      if self.lastDevice != id { self.engine.forceReset() }
      self.lastDevice = id
      self.owner = id
      let allowed =
        self.modifier == 0 || flags.contains(self.modifier == 1 ? .maskSecondaryFn : .maskAlternate)
      let frame = TouchFrame(
        timestamp: now, touches: points, modifierGuardSatisfied: allowed,
        fineControlHeld: flags.contains([.maskShift, .maskAlternate]))
      let results = self.engine.process(frame)
      let sliding: Bool
      if case .sliding = self.engine.state { sliding = true } else { sliding = false }
      self.safety.update(self.engine.slide, frame: now, hold: sliding && self.hold)
      if case .lost(_, let since) = self.engine.state, since == now {
        self.queue.asyncAfter(deadline: .now() + 0.181) {
          if case .lost(_, let stamp) = self.engine.state, stamp == since { self.clear() }
        }
      }
      if self.engine.state == .idle { self.owner = nil }
      if !results.isEmpty { self.deliver(results, id, self.generation, now) }
    }
  }
}
final class Coordinator: NSObject, NSApplicationDelegate {
  static let sharedStore = SettingsStore()
  let store = Coordinator.sharedStore, bridge = MultitouchBridge(), session = Session(),
    system = SystemController()
  var hotkey = false, generation = 0
  var hide: DispatchWorkItem?
  func applicationDidFinishLaunching(_ notification: Notification) {
    let safety = session.safety
    safety.pause = { [weak self] in
      _ = self?.session.safety.pointer.enable(false)
      self?.store.prefs.isPaused = true
    }
    hotkey = safety.install()
    safety.expired = { [weak session] end in
      session?.queue.async { [weak session] in
        guard let session, session.safety.stillExpired(end) else { return }
        session.clear()
      }
    }
    safety.pointer.recover = { [weak self] in self?.configure() }
    store.update = { [weak self] in self?.configure() }
    system.hint = { [weak self] message in
      self?.store.hint = message
      self?.hide?.cancel()
      let h = DispatchWorkItem { [weak self] in self?.store.hint = "" }
      self?.hide = h
      DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: h)
    }
    bridge.reset = { [weak self] in
      self?.disable()
      self?.system.haptic.reset()
    }
    bridge.changed = { [weak self] state in
      guard let self else { return }
      switch state {
      case .available(let n): store.device = n == 0 ? "Connect a trackpad" : ""
      case .unsupported(let reason): store.device = reason
      }
      store.backlight = system.backlight
      configure()
    }
    session.deliver = { [weak self] events, id, token, time in
      DispatchQueue.main.async {
        guard let self, self.generation == token else { return }
        if !AXIsProcessTrusted() {
          self.configure()
          return
        }
        guard ProcessInfo.processInfo.systemUptime - time < 0.25 else { return }
        let p = self.store.prefs
        for e in events {
          switch e {
          case .step(let z, let d, let f): self.system.step(z, d, f, p, self.bridge.ids[id] ?? 0)
          case .swipe(_, let d): self.system.action(Corner(action: d > 0 ? .next : .previous), p)
          case .doubleTap(let z):
            self.system.action(
              zones.firstIndex(of: z).map { p.corners[$0] } ?? Corner(action: .playPause), p)
          default: break
          }
        }
      }
    }
    bridge.observe()
  }
  func disable() {
    bridge.listen(false)
    generation += 1
    _ = session.safety.pointer.enable(false)
    session.queue.sync {
      session.enabled = false
      session.clear()
    }
  }
  func configure() {
    disable()
    let p = store.prefs
    NSApp.appearance =
      p.appearance == 0 ? nil : NSAppearance(named: p.appearance == 1 ? .aqua : .darkAqua)
    store.trusted = AXIsProcessTrusted()
    store.warning = hotkey ? "" : "Emergency shortcut unavailable. Pointer Hold is off."
    guard store.trusted, !p.isPaused, !bridge.sleeping, !bridge.ids.isEmpty else {
      bridge.setRunning(false)
      return
    }
    let hold = hotkey && p.pointerHold && session.safety.pointer.enable(true)
    if hotkey && p.pointerHold && !hold {
      store.warning = "Pointer Hold unavailable. Try Reset Safety."
    }
    session.queue.sync {
      session.engine.thresholds = p.thresholds(store.backlight)
      session.enabled = true
      session.hold = hold
      session.modifier = p.modifierGuard
      session.generation = generation
    }
    let epoch = generation
    bridge.receive = { [weak session] in session?.receive(epoch, $0, $1, $2, $3) }
    bridge.listen(true)
    bridge.setRunning(true)
  }
  func applicationWillTerminate(_ notification: Notification) { bridge.stopAll() }
}
@main struct TrackedgeApp: App {
  @NSApplicationDelegateAdaptor(Coordinator.self) var coordinator
  @ObservedObject var store = Coordinator.sharedStore
  var body: some Scene {
    MenuBarExtra {
      MenuBarPopover(store: store)
    } label: {
      Image(systemName: store.prefs.isPaused ? "pause.circle" : "rectangle.and.hand.point.up.left")
        .accessibilityLabel("Trackedge")
    }
    .menuBarExtraStyle(.window)
  }
}
