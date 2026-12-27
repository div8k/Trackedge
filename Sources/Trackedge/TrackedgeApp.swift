import SwiftUI

// All recognizer state lives on this queue. Never wait for AppKit here.
// Mutable recognition state is confined to queue. receive only enqueues
// value frames. The main thread configures state through queue.sync.
final class Session: @unchecked Sendable {
  let queue = DispatchQueue(label: "dev.trackedge.gesture", qos: .userInteractive)
  let safety = SafetyWatchdog()
  var engine = GestureStateMachine()
  var defaults = GestureThresholds()
  var calibrated = [UInt: GestureThresholds]()
  var enabled = false, hold = false
  var modifier = 0
  var owner: UInt?
  var ignoredUntilLift = Set<UInt>()
  private var lastDevice: UInt?
  var generation = 0
  private var requestingHold = false
  var holdChanged: (Int, Bool) -> Void = { _, _ in }
  private func requestHold(_ next: Bool) {
    guard next != requestingHold else { return }
    requestingHold = next
    holdChanged(generation, next)
  }
  // A reset must not convert an existing drag into a fresh edge landing.
  func invalidateContact() {
    if let owner {
      switch engine.state {
      case .candidate, .sliding, .spent: ignoredUntilLift.insert(owner)
      case .idle, .lost: break
      }
    }
    clear()
  }
  var deliver: ([GestureOutput], UInt, Int, Double) -> Void = { _, _, _, _ in }
  func clear() {
    safety.stop()
    requestHold(false)
    engine.forceReset()
    owner = nil
    lastDevice = nil
  }
  func receive(_ epoch: Int, _ id: UInt, _ now: Double, _ points: [TouchPoint], _ flags: CGEventFlags,
               _ gate: ContactGate? = nil, _ ticket: Int = 0) {
    queue.async {
      guard self.enabled, self.generation == epoch else { return }
      defer {
        if self.owner == id && self.engine.state == .spent || self.ignoredUntilLift.contains(id) {
          gate?.markSpent(ticket)
        }
      }
      if self.ignoredUntilLift.contains(id) || (self.owner != nil && self.owner != id) {
        if points.isEmpty { self.ignoredUntilLift.remove(id) }
        else { self.ignoredUntilLift.insert(id) }
        return
      }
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
      guard self.owner != nil || !points.isEmpty else { return }
      // Pending taps survive a lift, but must never span devices.
      if self.lastDevice != id {
        self.engine.forceReset()
        self.engine.thresholds = self.calibrated[id] ?? self.defaults
      }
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
      self.requestHold(sliding && self.hold)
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
@MainActor final class Coordinator: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let store = SettingsStore(), bridge = MultitouchBridge(), session = Session(),
    system = SystemController()
  private var approvals = SessionApprovals()
  private var reviewPanel: NSPanel?
  private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let popover = NSPopover()
  var generation = 0
  var hide: DispatchWorkItem?
  func applicationDidFinishLaunching(_ notification: Notification) {
    item.button?.target = self
    item.button?.action = #selector(toggleMenu)
    popover.delegate = self
    popover.animates = false
    store.startCalibration = { [weak self] in self?.beginCalibration() }
    store.closePopover = { [weak self] in self?.popover.close() }
    store.showControls = { [weak self] in
      self?.store.showingSetup = false
      self?.popover.behavior = .transient
    }
    refreshIcon()
    let safety = session.safety
    safety.pause = { [weak self] in
      _ = self?.session.safety.pointer.enable(false)
      self?.store.prefs.isPaused = true
    }
    store.hotkeyAvailable = safety.install()
    // The tap is disabled at idle. The serial recognizer transitions it
    // only on entry/exit, never for every HID frame.
    session.holdChanged = { [weak self] epoch, active in
      DispatchQueue.main.async {
        guard let self, epoch == self.generation, self.store.calibration == nil else { return }
        let pointer = self.session.safety.pointer
        if active && !AXIsProcessTrusted() { self.configure(); return }
        if !pointer.enable(active) && active {
          pointer.release()
          self.session.queue.sync { self.session.hold = false }
          self.store.warning = "Pointer Hold unavailable. Try Reset Safety or remove (−) and re-add (+) Trackedge in \(ControlPermission().title)."
        }
      }
    }
    // Coalesce trust checks on main. Never block the deadline timer on AX.
    let probe = DispatchSource.makeUserDataAddSource(queue: .main)
    probe.setEventHandler { [weak self] in
      guard let self, self.store.trusted, !AXIsProcessTrusted() else { return }
      self.configure()
    }
    probe.resume()
    safety.checkTrust = { probe.add(data: 1) }
    safety.expired = { [weak session] end in
      session?.queue.async { [weak session] in
        guard let session, session.safety.stillExpired(end) else { return }
        session.invalidateContact()
      }
    }
    safety.pointer.recover = { [weak self] in
      guard let self, self.store.calibration == nil, self.reviewPanel == nil else { return }
      self.configure()
    }
    store.update = { [weak self] in self?.configure() }
    system.hint = { [weak self] message in
      self?.store.hint = message
      self?.hide?.cancel()
      let h = DispatchWorkItem { [weak self] in self?.store.hint = "" }
      self?.hide = h
      DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: h)
    }
    bridge.reset = { [weak self] in
      self?.discardCalibration()
      self?.disable(keepingContact: false)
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
          case .step(let z, let d, let f):
            guard let edge = Edge.allCases.first(where: { $0.zone == z }) else { continue }
            let action = p.action(edge, backlight: self.store.backlight)
            let sent = self.system.step(action, d, f, p, self.bridge.ids[id] ?? 0)
            if !self.store.progress.confirmed, self.store.progress.confirmStep(dispatched: sent) {
              self.confirmFirstSlide()
            }
          case .swipe(_, let d): self.system.action(Corner(action: d > 0 ? .next : .previous), p)
          case .doubleTap(let z):
            if let i = zones.firstIndex(of: z) {
              self.handleCorner(i, p)
            } else if p.thresholds(self.store.backlight).mediaEdges.contains(z) {
              self.system.action(Corner(action: .playPause), p)
            }
          default: break
          }
        }
      }
    }
    bridge.observe()
    if !store.progress.welcomed { scheduleWelcome() }
  }

  // The status item's window can attach after applicationDidFinishLaunching.
  // Bound retries to startup and only persist success in popoverDidShow.
  private func scheduleWelcome(attempts: Int = 8) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      guard let self, !self.store.progress.welcomed, !self.popover.isShown,
        self.reviewPanel == nil else { return }
      if self.item.button?.window != nil { self.openMenu() }
      if attempts > 1 && !self.popover.isShown { self.scheduleWelcome(attempts: attempts - 1) }
    }
  }

  @objc private func toggleMenu() {
    if popover.isShown { popover.close() } else { openMenu() }
  }

  private func openMenu() {
    guard let button = item.button, !popover.isShown else { return }
    if store.trusted != AXIsProcessTrusted() { configure() }
    store.showingSetup = !store.progress.welcomed || !store.trusted
    // Setup stays visible while the user switches to System Settings.
    popover.behavior = store.showingSetup ? .applicationDefined : .transient
    let host = NSHostingController(rootView: MenuBarPopover(store: store))
    host.sizingOptions = [.preferredContentSize]
    popover.contentViewController = host
    popover.contentSize = host.view.fittingSize
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
  }

  func popoverDidShow(_ notification: Notification) {
    if store.showingSetup && !store.progress.welcomed { store.progress.didShowWelcome() }
  }

  func popoverDidClose(_ notification: Notification) {
    if store.calibration != nil { configure() }
    popover.contentViewController = nil
    store.showingSetup = false
  }

  private func refreshIcon() {
    let symbol = store.prefs.isPaused ? "pause.circle" :
      store.showConfirmation ? "checkmark.circle.fill" : "rectangle.and.hand.point.up.left"
    item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Trackedge")
    item.button?.toolTip = store.prefs.isPaused ? "Trackedge paused" :
      store.showConfirmation ? "Trackedge · First slide detected" : "Trackedge"
  }

  private func confirmFirstSlide() {
    store.showConfirmation = true
    refreshIcon()
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      self?.store.showConfirmation = false
      self?.refreshIcon()
    }
  }
  private func handleCorner(_ i: Int, _ prefs: Preferences) {
    let corner = prefs.corners[i]
    if corner.action == .focus && !prefs.validFocus {
      system.hint("Enter a valid Focus shortcut name.")
      return
    }
    if corner.action == .custom && corner.shortcut?.valid != true {
      system.hint("Record a valid shortcut first.")
      return
    }
    guard let binding = CornerBinding.sensitive(corner, focus: prefs.focus),
      !approvals.allows(binding, at: i) else {
      system.action(corner, prefs)
      return
    }
    // No modal loop, no replay and no input suppression during consent.
    popover.close()
    disable()
    let token = generation
    let finish: (Bool) -> Void = { [weak self] allow in
      guard let self, self.generation == token else { return }
      if allow, AXIsProcessTrusted(), !self.store.prefs.isPaused {
        self.approvals.approve(binding, at: i)
      }
      self.configure()
    }
    let location = ["top left", "top right", "bottom left", "bottom right"][i]
    let panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
    panel.title = "Trackedge"
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    let view = NSHostingView(rootView: VStack(alignment: .leading, spacing: 12) {
      Text("Allow the \(location) corner until you quit?").font(.headline)
      Text(verbatim: binding.description).fixedSize(horizontal: false, vertical: true)
      Text("Allow only actions you recognize. Double-tap again to run it.")
      HStack {
        Spacer()
        Button("Cancel") { finish(false) }.keyboardShortcut(.cancelAction)
        Button("Allow for This Session") { finish(true) }
      }
    }.padding(18).frame(width: 390))
    panel.contentView = view
    panel.setContentSize(view.fittingSize)
    panel.center()
    reviewPanel = panel
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }

  private func beginCalibration() {
    guard store.calibration == nil, !store.prefs.isPaused, !bridge.sleeping,
      !bridge.pads.isEmpty, AXIsProcessTrusted(), popover.isShown else { return }
    disable(keepingContact: false)
    let epoch = generation
    let model = CalibrationModel(pads: bridge.pads, profiles: store.profiles, prefs: store.prefs)
    model.finish = { [weak self, weak model] choice in
      guard let self, let model, self.store.calibration === model, self.generation == epoch else { return }
      if let pad = self.bridge.pads[model.selected], AXIsProcessTrusted(), !self.bridge.sleeping {
        switch choice {
        case .cancel: break
        case .reset: self.store.save(nil, for: pad)
        case .save:
          guard model.run.step == .summary else { return }
          self.store.save(model.run.profile, for: pad)
        }
      }
      self.configure()
    }
    store.calibration = model
    popover.behavior = .applicationDefined
    bridge.receive = { [weak model] id, time, points, _, _, _ in
      DispatchQueue.main.async { [weak model] in
        model?.receive(id, time, points)
      }
    }
    bridge.listen(true)
    bridge.setRunning(true)
  }

  private func discardCalibration() {
    guard let model = store.calibration else { return }
    bridge.listen(false)
    model.discard()
    bridge.receive = nil
    store.calibration = nil
    popover.behavior = store.showingSetup ? .applicationDefined : .transient
  }

  func disable(keepingContact: Bool = true) {
    reviewPanel?.close()
    reviewPanel = nil
    bridge.listen(false)
    generation += 1
    _ = session.safety.pointer.enable(false)
    session.queue.sync {
      session.enabled = false
      session.invalidateContact()
      if !keepingContact { session.ignoredUntilLift.removeAll() }
    }
  }
  func configure() {
    let lifting = store.calibration?.down ?? []
    discardCalibration()
    disable()
    refreshIcon()
    let p = store.prefs
    approvals.reconcile(p)
    NSApp.appearance =
      p.appearance == 0 ? nil : NSAppearance(named: p.appearance == 1 ? .aqua : .darkAqua)
    store.trusted = AXIsProcessTrusted()
    let hotkey = store.hotkeyAvailable
    store.warning = hotkey ? "" : "Emergency shortcut unavailable. Pointer Hold is off."
    guard store.trusted, !p.isPaused, !bridge.sleeping, !bridge.ids.isEmpty else {
      session.queue.sync { session.ignoredUntilLift.removeAll() }
      bridge.setRunning(false)
      return
    }
    let hold = hotkey && p.pointerHold
    session.queue.sync {
      session.ignoredUntilLift.formUnion(lifting)
      let base = p.thresholds(store.backlight)
      session.defaults = base
      session.calibrated = bridge.pads.compactMapValues { store.profiles[$0]?.applying(to: base) }
      session.engine.thresholds = base
      session.enabled = true
      session.hold = hold
      session.modifier = p.modifierGuard
      session.generation = generation
    }
    let epoch = generation
    bridge.receive = { [weak session] in session?.receive(epoch, $0, $1, $2, $3, $4, $5) }
    bridge.listen(true)
    bridge.setRunning(true)
  }
  func applicationWillTerminate(_ notification: Notification) { bridge.stopAll() }
}

@main struct TrackedgeApp {
  @MainActor static func main() {
    let app = NSApplication.shared
    let coordinator = Coordinator()
    app.delegate = coordinator
    withExtendedLifetime(coordinator) { app.run() }
  }
}
