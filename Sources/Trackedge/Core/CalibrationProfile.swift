import CryptoKit
import Foundation

struct PadIdentity: Equatable, Sendable {
  let key: String
  let name: String

  init(id: UInt64, builtIn: Bool?, family: Int32?, width: Int32?, height: Int32?) {
    let kind = builtIn.map { $0 ? "built-in" : "external" } ?? "unknown"
    let title = builtIn.map { $0 ? "Built-in Trackpad" : "External Trackpad" } ?? "Trackpad"
    // Never persist a pointer or the hardware ID. Without an ID, pads with
    // matching available characteristics deliberately share a fallback.
    let material = id != 0 ? "\(kind):\(id)" :
      "\(kind)-default:\(family ?? 0):\(width ?? 0)x\(height ?? 0)"
    key = Data(SHA256.hash(data: Data(material.utf8))).base64EncodedString()
    name = title + (id == 0 ? " (shared default)" : "")
  }
}

struct CalibrationProfile: Codable, Equatable, Sendable {
  var palmSizeThreshold: Float = 2.2
  var palmAxisThreshold: Float = 14
  var edgeWidth: Float = 0.06
  var activeYMin: Float = 0.14
  var activeYMax: Float = 0.86
  var stepDistance: Float = 0.032
  var tapMaxMove: Float = 0.025
  var doubleTapWindowMs: Double = 320

  func bounded() -> Self {
    var p = Self()
    func bound<T: BinaryFloatingPoint>(_ n: T, _ range: ClosedRange<T>, _ fallback: T) -> T {
      guard n.isFinite, n > 0 else { return fallback }
      return min(range.upperBound, max(range.lowerBound, n))
    }
    p.palmSizeThreshold = bound(palmSizeThreshold, 1.2...2.2, p.palmSizeThreshold)
    p.palmAxisThreshold = bound(palmAxisThreshold, 8...14, p.palmAxisThreshold)
    p.edgeWidth = bound(edgeWidth, 0.03...0.12, p.edgeWidth)
    p.stepDistance = bound(stepDistance, 0.015...0.060, p.stepDistance)
    p.tapMaxMove = bound(tapMaxMove, 0.012...0.040, p.tapMaxMove)
    p.doubleTapWindowMs = bound(doubleTapWindowMs, 180...450, p.doubleTapWindowMs)
    let low = bound(activeYMin, 0.14...0.70, p.activeYMin)
    let high = bound(activeYMax, 0.30...0.86, p.activeYMax)
    if high - low >= 0.15 { p.activeYMin = low; p.activeYMax = high }
    return p
  }

  func applying(to base: GestureThresholds) -> GestureThresholds {
    var t = base
    let p = bounded()
    t.edgeWidth = p.edgeWidth
    t.stepDistance = p.stepDistance
    t.tapMaxMove = p.tapMaxMove
    t.doubleTapWindowMs = p.doubleTapWindowMs
    t.palmAxisThreshold = p.palmAxisThreshold
    t.palmSizeThreshold = p.palmSizeThreshold
    let cap = min(p.activeYMax, t.activeArea.maxY(cornerSize: t.cornerSize))
    if cap - p.activeYMin >= 0.14 {
      t.activeYMin = p.activeYMin
      t.activeYMax = cap
    }
    return t
  }
}

struct CalibrationProfiles {
  private struct Archive: Codable {
    var version = 1
    var entries: [Entry] = []
  }
  private struct Entry: Codable {
    let key: String
    let profile: CalibrationProfile
  }
  private var archive = Archive()
  var count: Int { archive.entries.count }
  var data: Data? { try? JSONEncoder().encode(archive) }
  init(_ data: Data? = nil) {
    guard let data, data.count <= 16384,
      let saved = try? JSONDecoder().decode(Archive.self, from: data),
      saved.version == 1, saved.entries.count <= 16,
      Set(saved.entries.map(\.key)).count == saved.entries.count,
      saved.entries.allSatisfy({ Data(base64Encoded: $0.key)?.count == 32 &&
        $0.profile == $0.profile.bounded() }) else { return }
    archive = saved
  }
  subscript(_ pad: PadIdentity) -> CalibrationProfile? {
    get { archive.entries.first { $0.key == pad.key }?.profile }
    set {
      archive.entries.removeAll { $0.key == pad.key }
      if let newValue {
        if count == 16 { archive.entries.removeFirst() }
        archive.entries.append(Entry(key: pad.key, profile: newValue.bounded()))
      }
    }
  }
}

// Volatile step aggregates. No sample buffers, timestamps or coordinates are encoded.
struct CalibrationRun {
  enum Step: Int { case ready, palms, edges, slide, taps, summary }
  private(set) var step = Step.ready
  private(set) var profile = CalibrationProfile()
  private(set) var left = false, right = false
  private(set) var firstTap: (zone: TrackpadZone, time: Double, drift: Float)?
  private var started = 0.0
  private var previous = 0.0
  private var palmSize: Float = 0, palmAxis: Float = 0
  private var width: Float = 0, low: Float = 1, high: Float = 0
  private var waitForLift = false
  private struct Stroke {
    let start: TouchPoint
    let time: Double
    var low: Float, high: Float, drift: Float = 0
  }
  private var stroke: Stroke?

  mutating func start(at now: Double) {
    guard now.isFinite, now >= 0 else { return }
    self = Self()
    started = now
    previous = now
    step = .palms
  }

  mutating func finishPalms(at now: Double) {
    guard step == .palms, now.isFinite, now - started >= 3 else { return }
    // Keep the conservative defaults if the driver never reports palms.
    if palmSize > 1.3 { profile.palmSizeThreshold = palmSize * 0.90 }
    if palmAxis > 9 { profile.palmAxisThreshold = palmAxis * 0.90 }
    profile = profile.bounded()
    palmSize = 0
    palmAxis = 0
    step = .edges
  }

  mutating func consume(_ points: [TouchPoint], at now: Double) {
    guard step != .ready, step != .summary else { return }
    guard now.isFinite, now >= previous, points.allSatisfy(\.valid) else {
      stroke = nil; firstTap = nil; waitForLift = true
      return
    }
    previous = now
    if step == .palms {
      for p in points {
        palmSize = max(palmSize, p.size)
        palmAxis = max(palmAxis, p.majorAxis)
      }
      waitForLift = !points.isEmpty
      return
    }
    if waitForLift { waitForLift = !points.isEmpty; return }
    if let p = points.first {
      guard points.count == 1, p.size <= profile.palmSizeThreshold,
        p.majorAxis <= profile.palmAxisThreshold, stroke == nil || stroke?.start.id == p.id
      else { stroke = nil; firstTap = nil; waitForLift = true; return }
      var current = stroke ?? Stroke(start: p, time: now, low: p.y, high: p.y)
      current.low = min(current.low, p.y)
      current.high = max(current.high, p.y)
      current.drift = max(current.drift, hypot(p.x - current.start.x, p.y - current.start.y))
      stroke = current
      return
    }
    guard let s = stroke else { return }
    stroke = nil
    let p = s.start
    switch step {
    case .edges:
      let distance = min(p.x, 1 - p.x)
      guard p.x <= 0.12 || p.x >= 1 - Float(0.12), p.y > 0.14, p.y < 0.86 else { return }
      if p.x < 0.5 { left = true } else { right = true }
      width = max(width, distance + 0.015)
      low = min(low, s.low)
      high = max(high, s.high)
      if left && right {
        profile.edgeWidth = width
        profile.activeYMin = max(0.14, low - 0.18)
        profile.activeYMax = min(0.86, high + 0.18)
        profile = profile.bounded()
        width = 0; low = 1; high = 0
        step = .slide
      }
    case .slide:
      guard s.high - s.low >= 0.10 else { return }
      profile.stepDistance = (s.high - s.low) / 10
      profile = profile.bounded()
      step = .taps
    case .taps:
      guard let zone = GestureStateMachine().zone(p), zone.isCorner,
        now - s.time <= 0.220, s.drift <= 0.040 else { firstTap = nil; return }
      if let firstTap, firstTap.zone == zone, (0.06...0.45).contains(now - firstTap.time) {
        profile.tapMaxMove = max(firstTap.drift, s.drift) + 0.012
        profile.doubleTapWindowMs = (now - firstTap.time) * 1000 + 60
        profile = profile.bounded()
        self.firstTap = nil
        step = .summary
      } else { firstTap = (zone, now, s.drift) }
    default: break
    }
  }
}
