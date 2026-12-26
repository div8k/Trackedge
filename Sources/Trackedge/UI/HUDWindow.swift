import SwiftUI

@MainActor final class HUDWindow {
  lazy var panel: NSPanel = {
    let p = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 192, height: 46),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isFloatingPanel = true
    p.level = .statusBar
    p.ignoresMouseEvents = true
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    let v = NSVisualEffectView(frame: p.frame)
    v.material = .hudWindow
    v.blendingMode = .behindWindow
    v.state = .active
    v.wantsLayer = true
    v.layer?.cornerRadius = 14
    v.layer?.masksToBounds = true
    p.contentView = v
    return p
  }()
  var hide: DispatchWorkItem?
  func show(_ icon: String, _ text: String, _ level: Float? = nil) {
    guard let screen = NSScreen.main?.frame, let view = panel.contentView else { return }
    hide?.cancel()
    view.subviews.forEach { $0.removeFromSuperview() }
    let content = NSHostingView(
      rootView: HStack(spacing: 10) {
        Image(systemName: icon).font(.title3)
        if let level, level.isFinite {
          ProgressView(value: Double(min(1, max(0, level)))).frame(width: 82)
          Text(level, format: .percent.precision(.fractionLength(0))).monospacedDigit()
        } else {
          Text(text).lineLimit(1).minimumScaleFactor(0.75)
        }
      }.font(.headline).frame(width: 176, height: 46))
    content.frame = view.bounds
    view.addSubview(content)
    panel.setFrameOrigin(.init(x: screen.midX - 96, y: screen.minY + 110))
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    let item = DispatchWorkItem { [weak self] in
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.25
        self?.panel.animator().alphaValue = 0
      }
    }
    hide = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: item)
  }
}
