import CoreGraphics
import Foundation

enum EdgeAction: String, Codable, CaseIterable {
  case off = "Off", volume = "Volume", brightness = "Brightness", keyboard = "Keyboard light", media = "Media"
}
enum Edge: String, CaseIterable {
  case left = "Left", right = "Right", top = "Top", bottom = "Bottom"
  var zone: TrackpadZone {
    switch self {
    case .left: return .leftEdge
    case .right: return .rightEdge
    case .top: return .topEdge
    case .bottom: return .bottomEdge
    }
  }
}

enum TrackpadZone: Equatable, Hashable {
  case leftEdge, rightEdge, topEdge, bottomEdge
  case topLeftCorner, topRightCorner, bottomLeftCorner, bottomRightCorner

  var isCorner: Bool {
    switch self {
    case .topLeftCorner, .topRightCorner, .bottomLeftCorner, .bottomRightCorner: return true
    default: return false
    }
  }

  var isVerticalEdge: Bool { self == .leftEdge || self == .rightEdge }
  var isHorizontalEdge: Bool { self == .topEdge || self == .bottomEdge }
}

enum ActiveArea: String, CaseIterable, Codable {
  case full, bottomThreeQuarters, bottomHalf, bottomQuarter

  func maxY(cornerSize: Float) -> Float {
    switch self {
    case .full: return 1.0 - cornerSize  // 0.86
    case .bottomThreeQuarters: return 0.75
    case .bottomHalf: return 0.50
    case .bottomQuarter: return 0.32
    }
  }
}

struct TouchPoint: Equatable {
  let id: Int32
  let x: Float  // [0.0, 1.0]
  let y: Float  // [0.0, 1.0] (0=bottom, 1=top)
  let size: Float  // MTTouch.totalForce
  let majorAxis: Float  // MTTouch.majorAxis

  var valid: Bool {
    size.isFinite && majorAxis.isFinite && size >= 0 && majorAxis >= 0
      && (0...1).contains(x) && (0...1).contains(y)
  }
}

struct TouchFrame: Equatable {
  let timestamp: TimeInterval
  let touches: [TouchPoint]
  let modifierGuardSatisfied: Bool
  let fineControlHeld: Bool  // true if Shift+Option currently held
}

struct GestureThresholds: Equatable {
  var edgeWidth: Float = 0.06  // 6% (user range 0.03–0.12)
  var cornerSize: Float = 0.14  // 14% square corner region
  var slideStartThreshold: Float = 0.03  // 3% travel along edge axis to lock into .sliding
  var swipeDistance: Float = 0.12  // 12% horizontal travel on bottom edge for Prev/Next
  var stepDistance: Float = 0.032  // Distance per discrete volume/brightness/backlight step
  var lostGraceMs: Double = 180  // Brief lift tolerance during edge slide
  var doubleTapWindowMs: Double = 320  // Max interval between two taps in same corner
  var tapMaxMove: Float = 0.025  // Max drift during a single tap
  var tapMaxDurationMs: Double = 220  // Max contact duration for a valid tap
  var palmSizeThreshold: Float = 2.2  // Reject large palm contacts (totalForce)
  var palmAxisThreshold: Float = 14.0  // Reject large palm majorAxis
  var activeYMin: Float = 0.14, activeYMax: Float = 0.86
  var activeArea: ActiveArea = .bottomThreeQuarters
  var mediaEdges: Set<TrackpadZone> = [.bottomEdge]
  var leftEdgeEnabled = true, rightEdgeEnabled = true
  var topEdgeEnabled: Bool = true
  var bottomEdgeEnabled: Bool = true
  var bottomDoubleTapPlay: Bool = false
  var preciseSliding: Bool = false
}

struct SlideContext: Equatable {
  let zone: TrackpadZone
  let fingerId: Int32
  var accumulator: Float
  var lastPos: CGPoint
  var lastMoveTime: TimeInterval
}

struct PendingTap: Equatable {
  let zone: TrackpadZone
  let liftTime: TimeInterval
}

enum GestureState: Equatable {
  case idle
  case candidate(
    zone: TrackpadZone, fingerId: Int32, startPos: CGPoint, startTime: TimeInterval, maxDrift: Float
  )
  case sliding(SlideContext)
  case lost(slide: SlideContext, since: TimeInterval)
  case spent
}

enum GestureOutput: Equatable {
  case startSlide(zone: TrackpadZone)
  case endSlide
  case step(zone: TrackpadZone, delta: Int, fine: Bool)  // delta: +1 or -1
  case swipe(zone: TrackpadZone, direction: Int)  // +1 right (Next), -1 left (Prev)
  case doubleTap(zone: TrackpadZone)
}

struct GestureStateMachine {
  var thresholds = GestureThresholds()
  private(set) var state = GestureState.idle
  private var previousTime: TimeInterval?
  private var pendingTap: PendingTap?
  var slide: SlideContext? {
    switch state {
    case .sliding(let c), .lost(let c, _): return c
    default: return nil
    }
  }
  func zone(_ p: TouchPoint) -> TrackpadZone? {
    let t = thresholds
    let c = t.cornerSize
    let w = t.edgeWidth
    if p.x <= c || p.x >= 1 - c {
      if p.y <= c { return p.x <= c ? .bottomLeftCorner : .bottomRightCorner }
      if p.y >= 1 - c { return p.x <= c ? .topLeftCorner : .topRightCorner }
    }
    if p.y >= max(c, t.activeYMin) && p.y <= min(t.activeYMax, t.activeArea.maxY(cornerSize: c)) {
      if p.x <= w && t.leftEdgeEnabled { return .leftEdge }
      if p.x >= 1 - w && t.rightEdgeEnabled { return .rightEdge }
    }
    if p.y >= 1 - w && t.topEdgeEnabled { return .topEdge }
    if p.y <= w && t.bottomEdgeEnabled { return .bottomEdge }
    return nil
  }
  @discardableResult mutating func forceReset() -> [GestureOutput] {
    defer {
      state = .idle
      previousTime = nil
      pendingTap = nil
    }
    return slide == nil ? [] : [.endSlide]
  }
  mutating func cancel() -> [GestureOutput] {
    let result = forceReset()
    state = .spent
    return result
  }
  mutating func process(_ f: TouchFrame) -> [GestureOutput] {
    let t = thresholds
    let n = f.timestamp
    guard n.isFinite, n >= 0 else { return f.touches.isEmpty ? forceReset() : cancel() }
    if let previousTime {
      if n < previousTime {
        if state == .idle { pendingTap = nil }
        else { return f.touches.isEmpty ? forceReset() : cancel() }
      }
      switch state {
      case .candidate, .sliding:
        if n - previousTime >= 0.250 {
          return f.touches.isEmpty ? forceReset() : cancel()
        }
      default: break
      }
    }
    previousTime = n
    if f.touches.count > 1
      || f.touches.contains(where: {
        !$0.valid
          || $0.size > t.palmSizeThreshold || $0.majorAxis > t.palmAxisThreshold
      })
    {
      return cancel()
    }
    let p = f.touches.first
    let pos = CGPoint(x: CGFloat(p?.x ?? 0), y: CGFloat(p?.y ?? 0))
    switch state {
    case .spent: if p == nil { state = .idle }
    case .idle:
      guard let p else { return [] }
      guard let z = zone(p) else { return cancel() }
      guard f.modifierGuardSatisfied else {
        pendingTap = nil
        return []
      }
      state = .candidate(zone: z, fingerId: p.id, startPos: pos, startTime: n, maxDrift: 0)
    case .candidate(let z, let id, let start, let time, let drift):
      guard let p else {
        state = .idle
        guard f.modifierGuardSatisfied, z.isCorner || (t.mediaEdges.contains(z) && t.bottomDoubleTapPlay), drift <= t.tapMaxMove,
          (n - time) * 1000 <= t.tapMaxDurationMs + 1e-8
        else {
          pendingTap = nil
          return []
        }
        if let last = pendingTap, last.zone == z,
          (n - last.liftTime) * 1000 <= t.doubleTapWindowMs + 1e-8
        {
          pendingTap = nil
          return [.doubleTap(zone: z)]
        }
        pendingTap = PendingTap(zone: z, liftTime: n)
        return []
      }
      guard p.id == id, f.modifierGuardSatisfied else { return cancel() }
      let x = p.x - Float(start.x)
      let y = p.y - Float(start.y)
      state = .candidate(
        zone: z, fingerId: id, startPos: start, startTime: time, maxDrift: max(drift, hypot(x, y)))
      if z.isCorner { return [] }
      guard zone(p) == z else { return cancel() }
      let a = z.isVerticalEdge ? y : x
      let b = z.isVerticalEdge ? x : y
      if abs(b) > max(0.025, abs(a) * 1.2) { return cancel() }
      if t.mediaEdges.contains(z) {
        if abs(a) >= t.swipeDistance {
          _ = cancel()
          return [.swipe(zone: z, direction: a > 0 ? 1 : -1)]
        }
      } else if abs(a) >= t.slideStartThreshold {
        pendingTap = nil
        state = .sliding(
          SlideContext(zone: z, fingerId: id, accumulator: 0, lastPos: pos, lastMoveTime: n))
        return [.startSlide(zone: z)]
      }
    case .sliding(var c):
      guard let p else {
        state = .lost(slide: c, since: n)
        return []
      }
      guard p.id == c.fingerId, f.modifierGuardSatisfied, zone(p) == c.zone,
        n - c.lastMoveTime < 8 else { return cancel() }
      let a = c.zone.isVerticalEdge ? p.y - Float(c.lastPos.y) : p.x - Float(c.lastPos.x)
      c.lastPos = pos
      c.accumulator += a
      var out = [GestureOutput]()
      let step = max(0.015, t.stepDistance)
      while abs(c.accumulator) >= step {
        let sign = c.accumulator > 0 ? 1 : -1
        out.append(.step(zone: c.zone, delta: sign, fine: f.fineControlHeld || t.preciseSliding))
        c.accumulator -= Float(sign) * step
      }
      // Alternating sensor noise must not keep the pointer held indefinitely.
      if !out.isEmpty { c.lastMoveTime = n }
      state = .sliding(c)
      return out
    case .lost(let c, let since):
      if (n - since) * 1000 > t.lostGraceMs + 1e-8 {
        let ended = forceReset()
        if p != nil { return ended + process(f) }
        return ended
      }
      if let p {
        guard n - c.lastMoveTime < 8, zone(p) == c.zone, f.modifierGuardSatisfied else { return cancel() }
        state = .sliding(
          SlideContext(
            zone: c.zone, fingerId: p.id, accumulator: p.id == c.fingerId ? c.accumulator : 0,
            lastPos: pos, lastMoveTime: c.lastMoveTime)
        )
      }
    }
    return []
  }
}
