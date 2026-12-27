import Carbon
import Foundation
import os

final class SafetyWatchdog {
  let pointer = PointerFreezer()
  private let limit = OSAllocatedUnfairLock(initialState: 0.0)
  private var timer: DispatchSourceTimer?
  var checkTrust: @Sendable () -> Void = {}
  var expired: (Double) -> Void = { _ in }
  func stillExpired(_ end: Double) -> Bool { limit.withLock { $0 == end && end > 0 } }
  func update(_ slide: SlideContext?, frame: Double, hold: Bool) {
    guard let slide else {
      stop()
      return
    }
    let end = min(frame + 0.25, slide.lastMoveTime + 8)
    limit.withLock { $0 = end }
    pointer.hold(until: hold ? end : 0)
    if timer == nil {
      let gate = pointer
      let t = DispatchSource.makeTimerSource(
        queue: DispatchQueue(label: "dev.trackedge.safety", qos: .userInteractive))
      t.schedule(deadline: .now() + 0.1, repeating: .milliseconds(100), leeway: .milliseconds(2))
      t.setEventHandler { [weak self] in
        guard let self else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let due = self.limit.withLock { deadline -> Double? in
          guard deadline > 0, now >= deadline else { return nil }
          gate.release()
          return deadline
        }
        if let due { self.expired(due) } else { self.checkTrust() }
      }
      timer = t
      t.resume()
    }
  }
  func stop() {
    pointer.release()
    limit.withLock { $0 = 0 }
    timer?.cancel()
    timer = nil
  }
  var pause: () -> Void = {}
  var key: EventHotKeyRef?
  func install() -> Bool {
    var event = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    guard
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, _, ctx in
          if let ctx { Unmanaged<SafetyWatchdog>.fromOpaque(ctx).takeUnretainedValue().pause() }
          return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil) == noErr
    else { return false }
    return RegisterEventHotKey(
      53, UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: 0x5452_4B45, id: 1),
      GetApplicationEventTarget(), 0, &key) == noErr
  }
}
