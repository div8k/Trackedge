import SwiftUI

struct OnboardingView: View {
  @ObservedObject var store: SettingsStore
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Label("Allow Accessibility", systemImage: "hand.raised.fill").font(.headline)
      Text(
        "Trackedge uses Accessibility for media keys, shortcuts and optional Pointer Hold. Everything stays on your Mac."
      ).font(.callout)
      Button("Open System Settings") {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(
          URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        )
      }.buttonStyle(.borderedProminent)
    }.padding(10).background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
      .task {
        while !Task.isCancelled {
          if AXIsProcessTrusted() {
            store.update()
            break
          }
          do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { break }
        }
      }
  }
}
