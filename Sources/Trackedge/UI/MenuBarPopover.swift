import SwiftUI

struct MenuBarPopover: View {
  @ObservedObject var store: SettingsStore
  var p: Preferences { store.prefs }
  var status: String {
    p.isPaused
      ? "Paused"
      : store.trusted ? (store.device.isEmpty ? "Active" : "Waiting") : (store.showingSetup ? "Setup" : "Needs Permission")
  }
  var color: Color { p.isPaused ? .secondary : status == "Active" ? .green : .orange }
  @ViewBuilder var body: some View {
    if let model = store.calibration {
      CalibrationView(model: model)
    } else {
      controls
    }
  }
  private var controls: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Trackedge").font(.system(size: 18, weight: .bold, design: .rounded))
        HStack(spacing: 4) {
          Circle().fill(color).frame(width: 6, height: 6)
          Text(status).font(.caption.weight(.medium))
        }.padding(.horizontal, 7).padding(.vertical, 4).background(
          color.opacity(0.12), in: Capsule())
        Spacer()
        Button {
          store.prefs.isPaused.toggle()
        } label: {
          Image(systemName: p.isPaused ? "play.fill" : "pause.fill")
        }.help(p.isPaused ? "Resume" : "Pause")
        if store.showingSetup {
          Button { store.closePopover() } label: { Image(systemName: "xmark") }
            .buttonStyle(.plain).help("Close welcome").accessibilityLabel("Close welcome")
        }
      }
      if store.showingSetup {
        OnboardingView(store: store)
      } else if !store.trusted {
        VStack(alignment: .leading, spacing: 6) {
          Text("\(ControlPermission().directions)").font(.callout)
          PermissionButton()
        }
      } else if !p.isPaused && store.device.isEmpty {
        SlideGuide(store: store)
      }
      ForEach([store.device, store.warning, store.hint].filter { !$0.isEmpty }, id: \.self) {
        Text($0).font(.callout).foregroundStyle(.orange)
      }
      if store.showingSetup {
        Button("Show controls") { store.showControls() }
          .frame(maxWidth: .infinity)
      } else {
        segments($store.tab, ["Edges", "Corners", "Tuning", "System"])
        VStack(alignment: .leading, spacing: 11) {
          switch store.tab {
          case 0: edges
          case 1: corners
          case 2: tuning
          default: system
          }
        }.toggleStyle(RowSwitch()).controlSize(.small)
      }
      Divider()
      HStack {
        Text("Emergency Pause  ⌃⌥⌘⎋").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Quit Trackedge") { NSApp.terminate(nil) }.buttonStyle(.plain).font(.callout)
      }
    }.padding(15).frame(width: 320)
      .task(id: store.trusted) {
        guard !store.trusted else { return }
        while !Task.isCancelled {
          if AXIsProcessTrusted() { store.update(); return }
          do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
        }
      }
      .onChange(of: store.tab) { _ in cancel() }
      .onDisappear { cancel() }
  }
  func segments(_ selection: Binding<Int>, _ labels: [String]) -> some View {
    Picker("", selection: selection) {
      ForEach(labels.indices, id: \.self) { i in Text(labels[i]).tag(i) }
    }.labelsHidden().pickerStyle(.segmented)
  }
  func heading(_ text: String) -> some View {
    Text(text).font(.subheadline.bold()).foregroundStyle(.secondary)
  }
  @ViewBuilder var edges: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)).overlay(
        RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.25)))
      VStack {
        if store.backlight && p.topEdgeEnabled {
          Label("Keyboard", systemImage: "light.max").foregroundStyle(.secondary)
        }
        Spacer()
        HStack {
          side(!p.swapSides)
          Spacer()
          Image(systemName: "arrow.up.arrow.down").foregroundStyle(.tertiary)
          Spacer()
          side(p.swapSides)
        }
        Spacer()
        if p.bottomEdgeEnabled { Text("⏮   Media   ⏭").foregroundStyle(.secondary) }
      }.font(.caption.weight(.medium)).padding(10)
    }.frame(height: 104)
    Toggle("Swap left and right", isOn: $store.prefs.swapSides)
    HStack {
      Text("Active area")
      Spacer()
      Picker("", selection: $store.prefs.activeArea) {
        Text("Full edge").tag(ActiveArea.full)
        Text("Bottom ¾").tag(ActiveArea.bottomThreeQuarters)
        Text("Bottom ½").tag(ActiveArea.bottomHalf)
        Text("Bottom ¼").tag(ActiveArea.bottomQuarter)
      }.labelsHidden().frame(width: 120)
    }
    Divider()
    if store.backlight { Toggle("Top · Keyboard backlight", isOn: $store.prefs.topEdgeEnabled) }
    Toggle("Bottom · Previous / next", isOn: $store.prefs.bottomEdgeEnabled)
    Toggle("Double-tap to play or pause", isOn: $store.prefs.bottomDoubleTapPlay).disabled(
      !p.bottomEdgeEnabled)
    Toggle("Guard against launching Music", isOn: $store.prefs.mediaLaunchGuard)
  }
  func side(_ brightness: Bool) -> some View {
    Label(
      brightness ? "Brightness" : "Volume",
      systemImage: brightness ? "sun.max.fill" : "speaker.wave.2.fill"
    ).foregroundStyle(brightness ? Color.orange : .blue)
  }
  @ViewBuilder var corners: some View {
    heading("Double-tap a corner")
    ForEach(0..<4, id: \.self) { i in
      HStack {
        Text(["◰  Top left", "◳  Top right", "◱  Bottom left", "◲  Bottom right"][i])
        Spacer()
        Picker(
          "",
          selection: $store.prefs.corners[i].action
        ) {
          ForEach(Action.allCases, id: \.self) { a in Text(a.rawValue).tag(a) }
        }.labelsHidden().frame(width: 150)
      }.onChange(of: p.corners[i].action) { _ in cancel() }
      if p.corners[i].action == .custom {
        Button(
          store.recording == i
            ? "Press keys · Esc cancels"
            : p.corners[i].label.isEmpty
              ? "Record shortcut…" : p.corners[i].label + " · Record again"
        ) { record(i) }.frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
    if p.corners.contains(where: { $0.action == .focus }) {
      TextField("Focus shortcut", text: Binding(get: { p.focus }, set: { value in
        if value.utf8.count <= 512 { store.prefs.focus = value }
      }))
    }
    Text("Tap twice quickly in the same corner. Lift your finger between taps.").font(
      .callout
    ).foregroundStyle(.secondary)
  }
  func cancel() {
    if let monitor = store.monitor { NSEvent.removeMonitor(monitor) }
    store.monitor = nil
    store.recording = nil
  }
  func record(_ i: Int) {
    cancel()
    store.recording = i
    store.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
      defer { cancel() }
      guard e.keyCode != 53 else { return nil }
      let flags = e.modifierFlags.intersection([.command, .control, .option, .shift, .function])
      let label =
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
        + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
      let key =
        e.keyCode == 49 ? "Space" : e.charactersIgnoringModifiers?.uppercased() ?? String(e.keyCode)
      let shortcut = RecordedShortcut(keyCode: e.keyCode, modifiersRawValue: UInt64(flags.rawValue))
      guard shortcut.valid, (label + key).utf8.count <= 256 else { return nil }
      store.prefs.corners[i] = Corner(
        action: .custom,
        shortcut: shortcut,
        label: label + key)
      return nil
    }
  }
  @ViewBuilder var tuning: some View {
    Button("Calibrate This Trackpad (20 s)") { store.startCalibration() }
      .disabled(!store.trusted || p.isPaused || !store.device.isEmpty)
    if store.profiles.count > 0 {
      Text("Saved profiles override the default width and sensitivity below. Reset a profile in Calibration.")
        .font(.caption).foregroundStyle(.secondary)
    }
    HStack {
      heading("Edge width")
      Spacer()
      Text(p.edgeWidth, format: .percent.precision(.fractionLength(0)))
    }
    Slider(value: $store.prefs.edgeWidth, in: 0.03...0.12, step: 0.01)
    heading("Slide sensitivity")
    HStack {
      Text("Fast")
      Slider(value: $store.prefs.stepDistance, in: 0.015...0.060)
      Text("Slow")
    }.font(.caption)
    heading("Haptic feedback")
    segments($store.prefs.hapticStrength, ["Off", "Light", "Medium", "Strong"])
    Toggle("Precise sliding · ⇧⌥", isOn: $store.prefs.preciseSliding)
    Toggle("Pointer Hold", isOn: $store.prefs.pointerHold)
    HStack {
      Text("Modifier guard")
      Spacer()
      Picker("", selection: $store.prefs.modifierGuard) {
        Text("Off").tag(0)
        Text("Fn").tag(1)
        Text("Option").tag(2)
      }.labelsHidden().frame(width: 120)
    }
    HStack {
      Text("On-screen display")
      Spacer()
      Picker("", selection: $store.prefs.hudStyle) {
        Text("Native").tag(0)
        Text("Floating").tag(1)
        Text("Both").tag(2)
      }.labelsHidden().frame(width: 120)
    }
  }
  @ViewBuilder var system: some View {
    Toggle("Launch at login", isOn: Binding(get: { store.login }, set: { store.launch($0) }))
    heading("Appearance")
    segments($store.prefs.appearance, ["System", "Light", "Dark"])
    Divider()
    Button("Reset Safety") { store.update() }
    Text("Releases the pointer and resets gesture recognition without changing your preferences.")
      .font(.callout).foregroundStyle(.secondary)
  }
}

private struct RowSwitch: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack {
      configuration.label
      Spacer()
      Toggle(isOn: configuration.$isOn) { configuration.label }.labelsHidden().toggleStyle(.switch)
    }
  }
}
