import SwiftUI

@MainActor final class CalibrationModel: ObservableObject {
  enum Choice { case save, reset, cancel }
  let pads: [UInt: PadIdentity]
  let profiles: CalibrationProfiles
  let prefs: Preferences
  @Published var selected: UInt
  @Published private(set) var run = CalibrationRun()
  private(set) var down = Set<UInt>()
  private var measuring = CalibrationRun()
  private var active = true
  var finish: (Choice) -> Void = { _ in }
  init(pads: [UInt: PadIdentity], profiles: CalibrationProfiles, prefs: Preferences) {
    self.pads = pads
    selected = pads.keys.min() ?? 0
    self.profiles = profiles
    self.prefs = prefs
  }
  var before: CalibrationProfile {
    if let pad = pads[selected], let saved = profiles[pad] { return saved }
    return CalibrationProfile(edgeWidth: Float(prefs.edgeWidth), stepDistance: Float(prefs.stepDistance))
  }
  func begin() {
    measuring.start(at: ProcessInfo.processInfo.systemUptime)
    run = measuring
  }
  func finishPalms() {
    guard active else { return }
    measuring.finishPalms(at: ProcessInfo.processInfo.systemUptime)
    run = measuring
  }
  func receive(_ id: UInt, _ time: Double, _ points: [TouchPoint]) {
    guard active, pads[id] != nil else { return }
    if points.isEmpty { down.remove(id) } else { down.insert(id) }
    guard id == selected else { return }
    measuring.consume(points, at: time)
    // Publish only progress changes. Never publish raw frames to the UI.
    if measuring.step != run.step || measuring.left != run.left || measuring.right != run.right ||
      (measuring.firstTap != nil) != (run.firstTap != nil) {
      run = measuring
    }
  }
  func discard() {
    active = false
    measuring = CalibrationRun()
    run = CalibrationRun()
    down.removeAll()
    finish = { _ in }
  }
}

struct CalibrationView: View {
  @ObservedObject var model: CalibrationModel
  let hotkeyAvailable: Bool
  private var run: CalibrationRun { model.run }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Calibrate trackpad").font(.title3.bold())
        Spacer()
        Button("Cancel") { model.finish(.cancel) }.keyboardShortcut(.cancelAction)
      }
      if model.pads.count > 1 && run.step == .ready {
        Picker("Device", selection: $model.selected) {
          ForEach(Array(model.pads.keys.sorted().enumerated()), id: \.element) { index, id in
            Text("\(index + 1) · \(model.pads[id]?.name ?? "Trackpad")").tag(id)
          }
        }
      } else {
        Text(model.pads[model.selected]?.name ?? "Trackpad").font(.headline)
      }
      Divider()
      if run.step != .ready && run.step != .summary {
        ProgressView(value: Double(run.step.rawValue), total: 4)
      }
      switch run.step {
      case .ready:
        Text("Rest your hands, reach both edges, slide once and double-tap a corner. Only the resulting settings are saved.")
        Button("Start · 20 seconds") { model.begin() }.buttonStyle(.borderedProminent)
      case .palms:
        Text("1 · Rest your palms").bold()
        Text("Relax your hands as if you were typing for three seconds. Then lift them.")
          .task {
            do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            model.finishPalms()
          }
      case .edges:
        Text("2 · Reach the edges").bold()
        Text("Touch each side between the corners. Lift between touches. If a check stays empty, move closer to the edge.")
        HStack { mark("Left", run.left); Spacer(); mark("Right", run.right) }
      case .slide:
        Text("3 · Find your pace").bold()
        Text("Slide one finger up or down at least a tenth of the trackpad, then lift.")
      case .taps:
        Text("4 · Double-tap a corner").bold()
        Text("Tap twice in the same corner, lifting between taps.")
        mark("First tap", run.firstTap != nil)
      case .summary:
        Text("Current → Suggested").font(.headline)
        let old = model.before
        let new = run.profile
        row("Edge width", percent(old.edgeWidth), percent(new.edgeWidth))
        row("Vertical range", band(old), band(new))
        row("Step distance", percent(old.stepDistance), percent(new.stepDistance))
        row("Palm size / axis", palm(old), palm(new))
        row("Tap drift", percent(old.tapMaxMove), percent(new.tapMaxMove))
        row("Tap interval", "\(Int(old.doubleTapWindowMs)) ms", "\(Int(new.doubleTapWindowMs)) ms")
        Text("Your active area still limits the vertical range.").font(.caption)
        Button("Save Profile") { model.finish(.save) }.buttonStyle(.borderedProminent)
      }
      if run.step == .ready || run.step == .summary {
        Button("Reset to Defaults") { model.finish(.reset) }
      }
      Divider()
      Text(hotkeyAvailable
        ? "Actions and Pointer Hold are off during calibration. Pause with ⌃⌥⌘⎋."
        : "Actions and Pointer Hold are off. Emergency shortcut unavailable. Choose Cancel to exit.")
        .font(.caption).foregroundStyle(.secondary)
    }.padding(16).frame(width: 320)
      .task {
        while !Task.isCancelled {
          guard AXIsProcessTrusted() else { model.finish(.cancel); return }
          do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
        }
      }
  }
  private func mark(_ title: String, _ done: Bool) -> some View {
    Label(title, systemImage: done ? "checkmark.circle.fill" : "circle")
      .foregroundStyle(done ? Color.green : Color.secondary)
  }
  private func row(_ name: String, _ a: String, _ b: String) -> some View {
    HStack { Text(name); Spacer(); Text("\(a) → \(b)").monospacedDigit() }.font(.callout)
  }
  private func percent(_ v: Float) -> String { String(format: "%.1f%%", v * 100) }
  private func band(_ p: CalibrationProfile) -> String {
    String(format: "%.0f–%.0f%%", p.activeYMin * 100, p.activeYMax * 100)
  }
  private func palm(_ p: CalibrationProfile) -> String {
    String(format: "%.1f/%.1f", p.palmSizeThreshold, p.palmAxisThreshold)
  }
}
