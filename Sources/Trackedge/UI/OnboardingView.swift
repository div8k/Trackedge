import SwiftUI

// Separate from gesture preferences so progress never resets a live slide.
struct OnboardingProgress {
  private let defaults: UserDefaults
  let inApplications: Bool
  private(set) var welcomed: Bool
  private(set) var tipsDismissed: Bool
  private(set) var confirmed: Bool

  init(defaults: UserDefaults = .standard, bundle: URL = Bundle.main.bundleURL,
       home: URL = FileManager.default.homeDirectoryForCurrentUser) {
    self.defaults = defaults
    let path = bundle.resolvingSymlinksInPath().standardizedFileURL.path
    inApplications = ["/Applications/", home.appendingPathComponent("Applications").path + "/"]
      .contains { path.hasPrefix($0) }
    welcomed = defaults.bool(forKey: "hasShownWelcome")
    tipsDismissed = defaults.bool(forKey: "didDismissSlideTips")
    confirmed = defaults.bool(forKey: "didConfirmFirstSlide")
  }

  var offerTips: Bool { !tipsDismissed && !confirmed }

  mutating func didShowWelcome() {
    welcomed = true
    defaults.set(true, forKey: "hasShownWelcome")
  }

  mutating func dismissTips() {
    tipsDismissed = true
    defaults.set(true, forKey: "didDismissSlideTips")
  }

  mutating func confirmStep(dispatched: Bool) -> Bool {
    guard dispatched, !confirmed else { return false }
    confirmed = true
    defaults.set(true, forKey: "didConfirmFirstSlide")
    return true
  }

  static func instruction(_ prefs: Preferences, backlight: Bool = true) -> String {
    let start = prefs.modifierGuard == 1 ? "Hold Fn and slide" :
      prefs.modifierGuard == 2 ? "Hold Option and slide" : "Slide"
    let assignments = Edge.allCases.map { prefs.action($0, backlight: backlight) }
    if assignments == [.brightness, .volume, backlight ? .keyboard : .off, .media] ||
       assignments == [.volume, .brightness, backlight ? .keyboard : .off, .media] {
      let edges = assignments[0] == .volume ? "Left for volume, right for brightness." : "Right for volume, left for brightness."
      let area = prefs.activeArea == .bottomQuarter ? "just above a bottom corner" : "the lower half of either edge"
      return "\(start) up from \(area).\n\(edges)"
    }
    let guardText = prefs.modifierGuard == 1 ? "Hold Fn and " : prefs.modifierGuard == 2 ? "Hold Option and " : ""
    let enabled = Edge.allCases.filter { prefs.action($0, backlight: backlight) != .off }
    guard let edge = enabled.first(where: { prefs.action($0, backlight: backlight) != .media }) ?? enabled.first
    else { return "All edges are off. Choose an action in Edges to try a gesture." }
    let action = prefs.action(edge, backlight: backlight)
    let verb = action == .media ? "swipe" : "slide"
    let direction = edge.zone.isVerticalEdge ? "up" : "right"
    let line = "\(guardText)\(verb) \(direction) along the \(edge.rawValue.lowercased()) edge for \(action.rawValue.lowercased())."
    return line.prefix(1).uppercased() + line.dropFirst()
  }
}

enum ControlPermission {
  case accessibility, deviceControl, override

  init(_ os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
    if os.majorVersion < 27 { self = .accessibility }
    else if os.majorVersion == 27 && os.minorVersion < 3 { self = .deviceControl }
    else { self = .override }
  }

  var title: String {
    switch self {
    case .accessibility: return "Accessibility"
    case .deviceControl: return "Device Control and Data Access"
    case .override: return "System & App Protection Override"
    }
  }
  var directions: String {
    "In Privacy & Security → \(title), select Trackedge and allow access." +
      (self == .override ? " A menu bar Live Activity may appear when Trackedge controls an app." : "")
  }
}

struct OnboardingView: View {
  @ObservedObject var store: SettingsStore
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("Welcome to Trackedge").font(.title2.bold())
      Label("Find Trackedge here in the menu bar.", systemImage: "rectangle.and.hand.point.up.left")
        .font(.callout).foregroundStyle(.secondary)
      Divider()
      VStack(alignment: .leading, spacing: 5) {
        step(1, "Install in Applications", store.progress.inApplications)
        if !store.progress.inApplications {
          Text("For reliable login, quit Trackedge, drag it to Applications, then reopen it there.")
            .font(.callout).foregroundStyle(.secondary)
        }
      }
      VStack(alignment: .leading, spacing: 7) {
        step(2, store.trusted ? "Control permission granted" : "Allow control of your Mac", store.trusted)
        if !store.trusted {
          Text("Trackedge needs access for media keys, shortcuts and Pointer Hold. \(ControlPermission().directions)")
            .font(.callout)
          PermissionButton()
        }
      }
      if store.trusted {
        if store.prefs.isPaused {
          Text("Press Play above to resume gestures.").font(.callout)
        } else if store.device.isEmpty {
          step(3, "Optional calibration", false)
          Button("Calibrate This Trackpad (20 s)") { store.startCalibration() }
          SlideGuide(store: store)
        }
      }
    }
  }

  private func step(_ number: Int, _ title: String, _ complete: Bool) -> some View {
    HStack(spacing: 7) {
      Image(systemName: complete ? "checkmark.circle.fill" : "\(number).circle.fill")
        .foregroundStyle(complete ? Color.green : Color.accentColor).font(.title3)
      Text(title).font(.headline)
    }
  }
}

struct PermissionButton: View {
  var body: some View {
    Button("Open System Settings") {
      _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
      let pane = ControlPermission() == .accessibility ? "Privacy_Accessibility" : "Privacy"
      if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
        NSWorkspace.shared.open(url)
      }
    }.buttonStyle(.borderedProminent)
  }
}

struct SlideGuide: View {
  @ObservedObject var store: SettingsStore
  var body: some View {
    if store.showConfirmation {
      Label("First slide detected", systemImage: "checkmark.circle.fill")
        .font(.headline).foregroundStyle(.green)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityAddTraits(.updatesFrequently)
    } else if store.progress.offerTips {
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Label("Try it now", systemImage: "hand.draw").font(.headline)
          Spacer()
          Button { store.progress.dismissTips() } label: { Image(systemName: "xmark") }
            .buttonStyle(.plain).help("Dismiss slide tips").accessibilityLabel("Dismiss slide tips")
        }
        Text(OnboardingProgress.instruction(store.prefs, backlight: store.backlight))
          .font(.callout).fixedSize(horizontal: false, vertical: true)
      }.padding(11).background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
  }
}
