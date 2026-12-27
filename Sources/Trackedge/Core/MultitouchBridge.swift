import AppKit
import Foundation
import IOKit
import os

// MARK: - C ABI Structs (arm64 & x86_64)

struct MTPoint {
  var x: Float
  var y: Float
}

struct MTVector {
  var position: MTPoint
  var velocity: MTPoint
}

struct MTTouch {
  var frame: Int32
  var timestamp: Double
  var identifier: Int32  // Stable per-finger ID across frames
  var state: Int32  // 1=notTouching, 2=starting, 3=hovering, 4=touching, 5=breaking, 6=lingering, 7=out
  var fingerID: Int32
  var handID: Int32
  var normalizedVector: MTVector  // position.x ∈ [0,1], position.y ∈ [0,1] (0=bottom, 1=top)
  var totalForce: Float  // Contact size/force proxy (used for palm rejection)
  var field9: Int32
  var angle: Float
  var majorAxis: Float
  var minorAxis: Float
  var absoluteVector: MTVector
  var field14: Int32
  var field15: Int32
  var density: Float
}

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTContactCallback =
  @convention(c) (
    MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32
  ) -> Int32

// MARK: - Dynamically Resolved Function Pointers

typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
typealias MTRegisterContactFrameFn = @convention(c) (MTDeviceRef, MTContactCallback) -> Void
typealias MTUnregisterContactFrameFn = @convention(c) (MTDeviceRef, MTContactCallback) -> Void
typealias MTDeviceStartFn = @convention(c) (MTDeviceRef, Int32) -> Void
typealias MTDeviceStopFn = @convention(c) (MTDeviceRef) -> Void

enum MultitouchAvailability: Equatable {
  case available(deviceCount: Int)
  case unsupported(reason: String)
}
// Resolve once for the process. Never unload code while callbacks are live.
private let mtHandle = OSAllocatedUnfairLock(uncheckedState: dlopen(
  "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY))
func symbol<T>(_ name: String, _ type: T.Type) -> T? {
  guard let h = mtHandle.withLockUnchecked({ $0 }), let f = dlsym(h, name) else { return nil }
  return unsafeBitCast(f, to: T.self)
}
// One gate per connected device and listening epoch. A queued .spent
// acknowledgement must never suppress the contact following a lift.
final class ContactGate: Sendable {
  private let state = OSAllocatedUnfairLock(initialState: (cycle: 0, spent: false, lifted: false))
  func ticket(lift: Bool) -> Int? {
    state.withLock {
      if lift && $0.lifted { return nil }
      $0.lifted = lift
      if lift { $0.cycle &+= 1; $0.spent = false }
      return $0.spent ? nil : $0.cycle
    }
  }
  func markSpent(_ ticket: Int) {
    state.withLock { if $0.cycle == ticket { $0.spent = true } }
  }
}
typealias FrameSink = @Sendable (UInt, Double, [TouchPoint], CGEventFlags, ContactGate, Int) -> Void
private struct Route: Sendable {
  let send: FrameSink
  let gates: [UInt: ContactGate]
}
private let sink = OSAllocatedUnfairLock<Route?>(initialState: nil)
private let callback: MTContactCallback = { device, buffer, count, _, _ in
  guard let device, (0...64).contains(count), count == 0 || buffer != nil,
    let route = sink.withLock({ $0 }) else { return 0 }
  let id = UInt(bitPattern: device)
  guard let gate = route.gates[id] else { return 0 }
  var first: TouchPoint?, second: TouchPoint?
  if let buffer {
    let contacts = buffer.assumingMemoryBound(to: MTTouch.self)
    for i in 0..<Int(count) {
      let t = contacts[i]
      guard t.state == 4 || t.state == 3 else { continue }
      let p = t.normalizedVector.position
      let point = TouchPoint(id: t.identifier, x: p.x, y: p.y, size: t.totalForce, majorAxis: t.majorAxis)
      if first == nil { first = point }
      else { second = point; break }
    }
  }
  guard let ticket = gate.ticket(lift: first == nil) else { return 0 }
  var points = [TouchPoint]()
  if let first { points.append(first) }
  if let second { points.append(second) }
  route.send(id, ProcessInfo.processInfo.systemUptime, points,
    CGEventSource.flagsState(.combinedSessionState), gate, ticket)
  return 0
}
private func drain(_ iterator: io_iterator_t) {
  while true {
    let item = IOIteratorNext(iterator)
    if item == 0 { return }
    IOObjectRelease(item)
  }
}
final class MultitouchBridge {
  let list = symbol("MTDeviceCreateList", MTDeviceCreateListFn.self)
  let register = symbol("MTRegisterContactFrameCallback", MTRegisterContactFrameFn.self)
  let unregister = symbol("MTUnregisterContactFrameCallback", MTUnregisterContactFrameFn.self)
  let start = symbol("MTDeviceStart", MTDeviceStartFn.self)
  let stop = symbol("MTDeviceStop", MTDeviceStopFn.self)
  let getID = symbol(
    "MTDeviceGetDeviceID",
    (@convention(c) (MTDeviceRef, UnsafeMutablePointer<UInt64>) -> Int32).self)
  let getFamily = symbol("MTDeviceGetFamilyID",
    (@convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>) -> Int32).self)
  let isBuiltIn = symbol("MTDeviceIsBuiltIn", (@convention(c) (MTDeviceRef) -> Bool).self)
  let dimensions = symbol("MTDeviceGetSensorSurfaceDimensions",
    (@convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self)
  private(set) var pads = [UInt: PadIdentity]()
  private var running = false
  var devices: CFArray?
  var ids = [UInt: UInt64]()
  var receive: FrameSink?
  var reset: () -> Void = {}
  var changed: (MultitouchAvailability) -> Void = { _ in }
  var sleeping = false
  var pending: DispatchWorkItem?
  let port = IONotificationPortCreate(kIOMainPortDefault)
  var iterators = [io_iterator_t]()
  func observe() {
    let nc = NSWorkspace.shared.notificationCenter
    nc.addObserver(
      self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
    nc.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    if let port {
      IONotificationPortSetDispatchQueue(port, .main)
      for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
        var i: io_iterator_t = 0
        if IOServiceAddMatchingNotification(
          port, kind, IOServiceMatching("AppleMultitouchDevice"),
          { ctx, i in
            drain(i)
            if let ctx {
              Unmanaged<MultitouchBridge>.fromOpaque(ctx).takeUnretainedValue().schedule(0.3)
            }
          }, Unmanaged.passUnretained(self).toOpaque(), &i) == 0
        {
          iterators.append(i)
          drain(i)
        }
      }
    }
    refresh()
  }
  @objc func sleep() {
    sleeping = true
    pending?.cancel()
    stopAll()
  }
  @objc func wake() {
    sleeping = false
    schedule(0.4)
  }
  func schedule(_ delay: Double) {
    guard !sleeping else { return }
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.refresh() }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }
  func stopAll() {
    listen(false)
    reset()
    setRunning(false)
    ids.removeAll()
    pads.removeAll()
    devices = nil
  }
  func refresh() {
    stopAll()
    guard !sleeping, MemoryLayout<MTTouch>.stride == 96, let list, register != nil, unregister != nil,
      start != nil, stop != nil, let array = list()?.takeRetainedValue()
    else {
      changed(.unsupported(reason: "Multitouch unavailable on this Mac"))
      return
    }
    devices = array
    for i in 0..<CFArrayGetCount(array) {
      guard let d = MTDeviceRef(mutating: CFArrayGetValueAtIndex(array, i)) else { continue }
      var id: UInt64 = 0
      if getID?(d, &id) != 0 { id = 0 }
      let key = UInt(bitPattern: d)
      ids[key] = id
      var family: Int32 = 0, width: Int32 = 0, height: Int32 = 0
      let hasFamily = getFamily?(d, &family) == 0 && family > 0
      let hasSize = dimensions?(d, &width, &height) == 0 && width > 0 && height > 0
      pads[key] = PadIdentity(id: id, builtIn: isBuiltIn?(d), family: hasFamily ? family : nil,
        width: hasSize ? width : nil, height: hasSize ? height : nil)
    }
    changed(.available(deviceCount: ids.count))
  }
  func setRunning(_ enabled: Bool) {
    guard running != enabled else { return }
    running = enabled
    for key in ids.keys {
      guard let d = MTDeviceRef(bitPattern: key) else { continue }
      if enabled {
        register?(d, callback)
        start?(d, 0)
      } else {
        unregister?(d, callback)
        stop?(d)
      }
    }
  }
  func listen(_ enabled: Bool) {
    let destination = enabled ? receive.map { Route(send: $0, gates: ids.mapValues { _ in ContactGate() }) } : nil
    sink.withLock { $0 = destination }
  }
  deinit {
    stopAll()
    iterators.forEach { IOObjectRelease($0) }
    if let port { IONotificationPortDestroy(port) }
  }
}
