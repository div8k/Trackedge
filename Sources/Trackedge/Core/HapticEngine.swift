import AppKit

final class HapticEngine {
  typealias Change = @convention(c) (CFTypeRef) -> Int32
  let create = symbol(
    "MTActuatorCreateFromDeviceID", (@convention(c) (UInt64) -> Unmanaged<CFTypeRef>?).self)
  let open = symbol("MTActuatorOpen", Change.self)
  let close = symbol("MTActuatorClose", Change.self)
  let play = symbol(
    "MTActuatorActuate", (@convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32).self)
  var handles = [UInt64: CFTypeRef]()
  func reset() {
    for h in handles.values { _ = close?(h) }
    handles.removeAll()
  }
  func tick(_ id: UInt64, _ pattern: Int32) {
    guard pattern != 0 else { return }
    if id != 0, handles[id] == nil, close != nil, let h = create?(id)?.takeRetainedValue(),
      open?(h) == 0
    {
      handles[id] = h
    }
    if let h = handles[id], play?(h, pattern, 0, 0, 0) == 0 { return }
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
  }
}
