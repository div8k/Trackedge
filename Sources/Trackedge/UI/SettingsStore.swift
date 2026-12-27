import ServiceManagement
import SwiftUI

enum Action: String, Codable, CaseIterable {
  case disabled = "Disabled"
  case muteAudio = "Mute Audio"
  case muteMic = "Mute Microphone"
  case playPause = "Play / Pause"
  case next = "Next Track"
  case previous = "Previous Track"
  case mission = "Mission Control"
  case spotlight = "Spotlight"
  case lock = "Lock Screen"
  case desktop = "Show Desktop"
  case screenshot = "Screenshot"
  case focus = "Do Not Disturb"
  case custom = "Custom Shortcut"
}
struct Corner: Codable, Equatable {
  var action = Action.disabled
  var shortcut: RecordedShortcut?
  var label = ""
}
struct Preferences: Codable, Equatable {
  var edgeWidth = 0.06, stepDistance = 0.032, activeArea = ActiveArea.bottomThreeQuarters
  var swapSides = false, topEdgeEnabled = true, bottomEdgeEnabled = true,
    bottomDoubleTapPlay = false, mediaLaunchGuard = true
  var hapticStrength = 1, preciseSliding = false, pointerHold = true, modifierGuard = 0,
    hudStyle = 0, appearance = 0, isPaused = false
  var corners = Array(repeating: Corner(), count: 4)
  var focus = "Toggle Focus"
  // Optional overrides keep saved v1 settings, including swap and disabled edges.
  var leftAction: EdgeAction?, rightAction: EdgeAction?, topAction: EdgeAction?, bottomAction: EdgeAction?
  func action(_ edge: Edge, backlight: Bool) -> EdgeAction {
    let choice: EdgeAction
    switch edge {
    case .left: choice = swapSides ? (rightAction ?? .volume) : (leftAction ?? .brightness)
    case .right: choice = swapSides ? (leftAction ?? .brightness) : (rightAction ?? .volume)
    case .top: choice = topAction ?? (topEdgeEnabled ? .keyboard : .off)
    case .bottom: choice = bottomAction ?? (bottomEdgeEnabled ? .media : .off)
    }
    return choice == .keyboard && !backlight ? .off : choice
  }
  mutating func assign(_ action: EdgeAction, to edge: Edge) {
    switch edge {
    case .left, .right:
      if (edge == .left) != swapSides { leftAction = action } else { rightAction = action }
    case .top: topAction = action
    case .bottom: bottomAction = action
    }
  }
  var validFocus: Bool {
    let name = focus.trimmingCharacters(in: .whitespacesAndNewlines)
    return !name.isEmpty && !name.hasPrefix("-") && focus.utf8.count <= 512
      && focus.rangeOfCharacter(from: .controlCharacters) == nil
  }
  static func restored(_ raw: Any?) -> Preferences? {
    guard let raw else { return Preferences() }
    guard let data = raw as? Data, !data.isEmpty, data.count <= 65536,
      let saved = try? JSONDecoder().decode(Self.self, from: data), saved.validSettings
    else { return nil }
    return saved
  }
  var validSettings: Bool {
    focus.utf8.count <= 512 && corners.count == 4
      && corners.allSatisfy { ($0.shortcut?.valid ?? true) && $0.label.utf8.count <= 256 }
      && (0...3).contains(hapticStrength)
      && (0.03...0.12).contains(edgeWidth) && (0.015...0.060).contains(stepDistance)
      && (0...2).contains(modifierGuard) && (0...2).contains(hudStyle)
      && (0...2).contains(appearance)
  }
  func thresholds(_ backlight: Bool) -> GestureThresholds {
    var t = GestureThresholds()
    t.edgeWidth = Float(edgeWidth)
    t.stepDistance = Float(stepDistance)
    t.activeArea = activeArea
    t.leftEdgeEnabled = action(.left, backlight: backlight) != .off
    t.rightEdgeEnabled = action(.right, backlight: backlight) != .off
    t.topEdgeEnabled = action(.top, backlight: backlight) != .off
    t.bottomEdgeEnabled = action(.bottom, backlight: backlight) != .off
    t.mediaEdges = Set(Edge.allCases.filter { action($0, backlight: backlight) == .media }.map(\.zone))
    t.bottomDoubleTapPlay = bottomDoubleTapPlay
    t.preciseSliding = preciseSliding
    return t
  }
}
let zones: [TrackpadZone] = [
  .topLeftCorner, .topRightCorner, .bottomLeftCorner, .bottomRightCorner,
]
@MainActor final class SettingsStore: ObservableObject {
  private(set) var profiles = CalibrationProfiles(UserDefaults.standard.data(forKey: "calibration.v1"))
  @Published var calibration: CalibrationModel?
  var startCalibration: () -> Void = {}
  func save(_ profile: CalibrationProfile?, for pad: PadIdentity) {
    profiles[pad] = profile
    if let data = profiles.data { UserDefaults.standard.set(data, forKey: "calibration.v1") }
  }
  var hotkeyAvailable = false
  @Published var progress = OnboardingProgress()
  @Published var showingSetup = false
  @Published var showConfirmation = false
  var closePopover: () -> Void = {}
  var showControls: () -> Void = {}
  @Published var tab = 0
  var monitor: Any?
  @Published var recording: Int?

  @AppStorage("preferences.v1") private var data = Data()
  @Published var prefs = Preferences() {
    didSet {
      guard prefs != oldValue else { return }
      data = (try? JSONEncoder().encode(prefs)) ?? Data()
      update()
    }
  }
  var update: () -> Void = {}
  @Published var trusted = false
  @Published var backlight = false
  @Published var login = false
  @Published var device = "Checking trackpad…"
  @Published var hint = ""
  @Published var warning = ""
  init() {
    if let saved = Preferences.restored(UserDefaults.standard.object(forKey: "preferences.v1")) {
      prefs = saved
    } else {
      prefs.isPaused = true
      hint = "Invalid settings. Review defaults before resuming."
    }
    login = SMAppService.mainApp.status == .enabled
  }
  func launch(_ value: Bool) {
    do {
      if value {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch { hint = error.localizedDescription }
    login = SMAppService.mainApp.status == .enabled
    if SMAppService.mainApp.status == .requiresApproval { hint = "Allow Trackedge in Login Items." }
  }
}

// Session-only capability. No defaults value or saved display label grants approval.
enum CornerBinding: Equatable {
  case custom(RecordedShortcut)
  case focus(Data)
  case builtIn(Action)

  static func sensitive(_ corner: Corner, focus: String) -> Self? {
    switch corner.action {
    case .custom:
      guard let shortcut = corner.shortcut, shortcut.valid else { return nil }
      return .custom(shortcut)
    case .focus: return .focus(Data(focus.utf8))
    case .muteMic, .screenshot, .lock, .spotlight, .desktop: return .builtIn(corner.action)
    default: return nil
    }
  }

  @MainActor var description: String {
    switch self {
    case .focus(let bytes): return "Run Apple Shortcut “" + String(decoding: bytes, as: UTF8.self) + "”"
    case .builtIn(let action): return action.rawValue
    case .custom(let key):
      let flags = CGEventFlags(rawValue: key.modifiersRawValue)
      let names: [(CGEventFlags, String)] = [
        (.maskSecondaryFn, "Fn"), (.maskControl, "Control"), (.maskAlternate, "Option"),
        (.maskShift, "Shift"), (.maskCommand, "Command")
      ]
      var parts = names.compactMap { flags.contains($0.0) ? $0.1 : nil }
      let code = "key code \(key.keyCode)"
      if let event = CGEvent(keyboardEventSource: nil, virtualKey: key.keyCode, keyDown: true),
        let chars = NSEvent(cgEvent: event)?.charactersIgnoringModifiers,
        !chars.isEmpty, chars.rangeOfCharacter(from: .controlCharacters) == nil {
        parts.append((key.keyCode == 49 ? "Space" : chars.uppercased()) + " (\(code))")
      } else { parts.append(code) }
      return parts.joined(separator: " + ")
    }
  }
}

struct SessionApprovals {
  private var granted: [Int: CornerBinding] = [:]
  mutating func approve(_ binding: CornerBinding, at index: Int) { granted[index] = binding }
  func allows(_ binding: CornerBinding, at index: Int) -> Bool { granted[index] == binding }
  mutating func reconcile(_ prefs: Preferences) {
    granted = granted.filter { i, binding in
      prefs.corners.indices.contains(i)
        && CornerBinding.sensitive(prefs.corners[i], focus: prefs.focus) == binding
    }
  }
}
