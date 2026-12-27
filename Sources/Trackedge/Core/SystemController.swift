import AppKit
import CoreAudio
import CoreGraphics
import IOKit

enum MediaKey: Int {
  case soundUp = 0
  case soundDown = 1
  case brightnessUp = 2
  case brightnessDown = 3
  case mute = 7
  case play = 16
  case next = 17
  case previous = 18
  case illuminationUp = 21
  case illuminationDown = 22
}

struct RecordedShortcut: Codable, Equatable {
  let keyCode: UInt16
  let modifiersRawValue: UInt64  // CGEventFlags.rawValue
  var valid: Bool {
    let mask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]
    return keyCode <= 126 && !(53...63).contains(keyCode) && modifiersRawValue & ~mask.rawValue == 0
  }
}

@MainActor final class SystemController {
  @discardableResult func postMediaKey(_ key: MediaKey, fineQuarterStep: Bool = false) -> Bool {
    let flags: NSEvent.ModifierFlags = fineQuarterStep ? [.shift, .option] : []
    func event(_ keyState: Int) -> CGEvent? {
      let data1 = (key.rawValue << 16) | (keyState << 8)
      return NSEvent.otherEvent(
          with: .systemDefined,
          location: .zero,
          modifierFlags: flags,
          timestamp: 0,
          windowNumber: 0,
          context: nil,
          subtype: 8,
          data1: data1,
          data2: -1
        )?.cgEvent
    }
    guard let down = event(0x0A), let up = event(0x0B) else { return false }
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
    return true
  }

  func synthesizeShortcut(keyCode: CGKeyCode, flags: CGEventFlags) {
    guard RecordedShortcut(keyCode: keyCode, modifiersRawValue: flags.rawValue).valid else { return }
    let source = CGEventSource(stateID: .hidSystemState)
    guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
    else { return }
    down.flags = flags
    up.flags = flags
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }
  let hud = HUDWindow()
  let haptic = HapticEngine()
  var hint: (String) -> Void = { _ in }
  private var savedInput: (id: UInt32, uid: String, level: Float)?
  private func inputUID(_ id: UInt32) -> String? {
    var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var uid: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: uid))
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &uid) == 0, let uid else { return nil }
    return uid.takeRetainedValue() as String
  }
  var backlight: Bool {
    let io = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOResources"))
    if io != 0 {
      defer { IOObjectRelease(io) }
      if let flag = IORegistryEntryCreateCFProperty(io, "KeyboardBacklight" as CFString, nil, 0)?
        .takeRetainedValue() as? Bool
      {
        return flag
      }
    }
    let legacy = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("AppleLMUController"))
    if legacy != 0 {
      IOObjectRelease(legacy)
      return true
    }
    return false
  }
  func read(_ id: UInt32, _ selector: UInt32, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal)
    -> UInt32?
  {
    var a = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
    var size: UInt32 = 4
    var v: UInt32 = 0
    guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == 0
    else { return nil }
    return v
  }
  func write(_ id: UInt32, _ selector: UInt32, _ scope: UInt32, _ value: UInt32) -> Bool {
    var a = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
    var v = value
    return AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) == 0
  }
  var output: UInt32 {
    read(UInt32(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
  }
  var mediaActive: Bool {
    Self.likelyPlayer(apps: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
      audioRunning: read(output, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1)
  }
  nonisolated static func likelyPlayer(apps: Set<String>, audioRunning: Bool) -> Bool {
    let players = ["com.apple.Music", "com.spotify.client", "com.apple.TV",
      "com.apple.QuickTimePlayerX", "org.videolan.vlc"]
    let browsers = ["com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
      "org.mozilla.firefox"]
    return !apps.isDisjoint(with: players) || (audioRunning && !apps.isDisjoint(with: browsers))
  }
  func mic(floating: Bool) {
    guard let id = read(UInt32(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
    else { return hint("No input device") }
    if savedInput?.id != id { savedInput = nil }
    let scope = kAudioObjectPropertyScopeInput
    let m = kAudioDevicePropertyMute
    let v = kAudioDevicePropertyVolumeScalar
    var muted = false
    if let old = read(id, m, scope) {
      muted = old == 0
      guard write(id, m, scope, muted ? 1 : 0) else { return hint("Microphone mute unavailable") }
    } else if let bits = read(id, v, scope) {
      let old = Float(bitPattern: bits)
      guard old.isFinite, (0...1).contains(old), let uid = inputUID(id) else {
        return hint("Cannot verify input level or device")
      }
      muted = old > 0
      let value: Float
      if muted { value = 0 }
      else if let savedInput, savedInput.uid == uid { value = savedInput.level }
      else { return hint("Restore this input in Sound settings") }
      guard write(id, v, scope, value.bitPattern) else { return hint("Input volume unavailable") }
      savedInput = muted ? (id, uid, old) : nil
    } else {
      return hint("Microphone mute unavailable")
    }
    guard read(UInt32(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice) == id
    else { return hint("Input changed. Check mute in Sound settings.") }
    let message = muted ? "Mic Muted" : "Mic Unmuted"
    if floating { hud.show(muted ? "mic.slash.fill" : "mic.fill", message) }
    else { hint(message) }
  }
  func run(_ path: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    if path.hasSuffix("shortcuts") {
      p.terminationHandler = { proc in
        if proc.terminationStatus != 0 {
          DispatchQueue.main.async { self.hint("Check the Focus shortcut name in Corners.") }
        }
      }
    }
    do { try p.run() } catch { hint(error.localizedDescription) }
  }
  func action(_ c: Corner, _ prefs: Preferences) {
    switch c.action {
    case .disabled: return
    case .muteAudio:
      if prefs.hudStyle == 1 {
        let id = output
        let scope = kAudioDevicePropertyScopeOutput
        if let old = read(id, kAudioDevicePropertyMute, scope),
          write(id, kAudioDevicePropertyMute, scope, old == 0 ? 1 : 0) {
          hud.show(old == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
            old == 0 ? "Muted" : "Unmuted")
          return
        }
      }
      postMediaKey(.mute)
    case .muteMic: return mic(floating: prefs.hudStyle != 0)
    case .playPause:
      guard !prefs.mediaLaunchGuard || mediaActive else { return }
      postMediaKey(.play)
    case .next: postMediaKey(.next)
    case .previous: postMediaKey(.previous)
    case .mission:
      NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
    case .spotlight: synthesizeShortcut(keyCode: 49, flags: .maskCommand)
    case .lock: synthesizeShortcut(keyCode: 12, flags: [.maskCommand, .maskControl])
    case .desktop: synthesizeShortcut(keyCode: 103, flags: [])
    case .screenshot: run("/usr/sbin/screencapture", ["-i", "-c"])
    case .focus:
      guard prefs.validFocus else { return hint("Enter a valid Focus shortcut name.") }
      run("/usr/bin/shortcuts", ["run", prefs.focus])
    case .custom:
      guard let s = c.shortcut, s.valid else { return }
      synthesizeShortcut(keyCode: s.keyCode, flags: .init(rawValue: s.modifiersRawValue))
    }
    if prefs.hudStyle != 0 { hud.show("checkmark.circle", c.action.rawValue) }
  }
  let display = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
  func brightness(_ new: Float? = nil) -> Float? {
    var displays = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(16, &displays, &count) == .success,
      let builtIn = displays.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }),
      let display
    else { return nil }
    if let new, let set = dlsym(display, "DisplayServicesSetBrightness") {
      let call = unsafeBitCast(set, to: (@convention(c) (UInt32, Float) -> Int32).self)
      return call(builtIn, new) == 0 ? new : nil
    }
    guard new == nil, let get = dlsym(display, "DisplayServicesGetBrightness") else { return nil }
    let call = unsafeBitCast(
      get, to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    var level: Float = 0
    return call(builtIn, &level) == 0 ? level : nil
  }
  func step(_ action: EdgeAction, _ delta: Int, _ fine: Bool, _ p: Preferences, _ device: UInt64) -> Bool {
    let up = delta > 0
    guard action != .off && action != .media else { return false }
    let keyboard = action == .keyboard
    let volume = action == .volume
    let key: MediaKey =
      keyboard
      ? (up ? .illuminationUp : .illuminationDown)
      : volume ? (up ? .soundUp : .soundDown) : (up ? .brightnessUp : .brightnessDown)
    let icon = keyboard ? "light.max" : volume ? "speaker.wave.2.fill" : "sun.max.fill"
    let name = keyboard ? "Keyboard" : volume ? "Volume" : "Brightness"
    let id = output
    let scope = kAudioDevicePropertyScopeOutput
    let v = kAudioDevicePropertyVolumeScalar
    @MainActor func level() -> Float? {
      keyboard ? nil : volume ? read(id, v, scope).map { Float(bitPattern: $0) } : brightness()
    }
    if p.hudStyle == 1, let old = level(), old.isFinite {
      let next = min(1, max(0, old + Float(delta) / (fine ? 64 : 16)))
      if volume ? write(id, v, scope, next.bitPattern) : brightness(next) != nil {
        hud.show(icon, name, next)
        haptic.tick(device, [0, 3, 4, 6][p.hapticStrength])
        return true
      }
    }
    guard postMediaKey(key, fineQuarterStep: fine && !keyboard) else { return false }
    haptic.tick(device, [0, 3, 4, 6][p.hapticStrength])
    if p.hudStyle != 0 {
      hud.afterLevelChange {
        self.hud.show(icon, name + (up ? " ↑" : " ↓"), level())
      }
    }
    return true
  }
}
