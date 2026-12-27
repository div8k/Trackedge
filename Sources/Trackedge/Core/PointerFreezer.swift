import AppKit
import os

// Port installation and recovery are main-thread only. The gesture and
// watchdog queues share only the locked deadline.
final class PointerFreezer: Sendable {
  // Coalesce the exceptional notification outside the event callback.
  private let recovery = DispatchSource.makeUserDataAddSource(queue: .main)
  nonisolated init() {
    recovery.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.recover() }
    }
    recovery.resume()
  }
  deinit { recovery.cancel() }
  @MainActor private var tap: CFMachPort?
  private let deadline = OSAllocatedUnfairLock(initialState: 0.0)
  @MainActor var recover: () -> Void = {}
  func release() { deadline.withLock { $0 = 0 } }
  func hold(until time: Double) { deadline.withLock { $0 = time } }
  var suppress: Bool {
    let now = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    return deadline.withLockIfAvailable { $0 > now } ?? false
  }
  @MainActor func enable(_ on: Bool) -> Bool {
    if let tap, !CFMachPortIsValid(tap) { self.tap = nil }
    if on && tap == nil {
      let mask: CGEventMask =
        (1 << CGEventType.mouseMoved.rawValue) | (1 << CGEventType.leftMouseDragged.rawValue)
      guard
        let port = CGEvent.tapCreate(
          tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
          eventsOfInterest: mask,
          callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<PointerFreezer>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
              _ = owner.deadline.withLockIfAvailable { $0 = 0 }
              owner.recovery.add(data: 1)
            } else if (type == .mouseMoved || type == .leftMouseDragged) && owner.suppress {
              return nil
            }
            return Unmanaged.passUnretained(event)
          }, userInfo: Unmanaged.passUnretained(self).toOpaque())
      else { return false }
      tap = port
      CFRunLoopAddSource(
        CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: on)
      if !CFMachPortIsValid(tap) || CGEvent.tapIsEnabled(tap: tap) != on {
        CFMachPortInvalidate(tap)
        self.tap = nil
        return false
      }
    }
    return true
  }
}
