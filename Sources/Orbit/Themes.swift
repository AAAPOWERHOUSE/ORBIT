import AppKit
import QuartzCore
import SwiftUI

enum Theme: String, CaseIterable {
  case cosmic = "cosmic"
  case earth = "earth"
  case obsidian = "obsidian"
  case frost = "frost"

  var displayName: String {
    switch self {
    case .cosmic: return "Cosmic Purple"
    case .earth: return "Earthly Green"
    case .obsidian: return "Obsidian Dark"
    case .frost: return "Frosted Light"
    }
  }

  static func saved(in defaults: UserDefaults) -> Theme {
    if let id = defaults.string(forKey: "themeID"), let theme = Theme(rawValue: id) { return theme }
    // These 1.3 preference values must stay fixed even if the labels change.
    let legacy: [String: Theme] = [
      "Cosmic Purple": .cosmic, "Earthly Green": .earth,
      "Obsidian Dark": .obsidian, "Frosted Light": .frost,
    ]
    let theme = legacy[defaults.string(forKey: "palette") ?? ""] ?? .cosmic
    defaults.set(theme.rawValue, forKey: "themeID")
    return theme
  }
  var light: Bool { self == .frost }
  var text: Color { light ? Color(rgb: 0x15243D) : .white }
  var muted: Color {
    switch self {
    case .cosmic: return Color(rgb: 0xB5B0D4)
    case .earth: return Color(rgb: 0xB3DCD7)
    case .obsidian: return Color(rgb: 0xD1CCCA)
    case .frost: return Color(rgb: 0x425978)
    }
  }
  var accent: Color {
    switch self {
    case .cosmic: return Color(rgb: 0xCE9EF2)
    case .earth: return Color(rgb: 0x4EE2C1)
    case .obsidian: return Color(rgb: 0xF7B246)
    case .frost: return Color(rgb: 0x306CE2)
    }
  }
  var stops: [Color] {
    switch self {
    case .cosmic: return [0x8EE8FF, 0x7AB0FF, 0xBAA3FF, 0xFF94D6].map { Color(rgb: $0) }
    case .earth: return [0x9ADDFF, 0x428AFF, 0x17DDD4, 0x5CEE93].map { Color(rgb: $0) }
    case .obsidian: return [0xE02535, 0xFF6230, 0xFF9E30, 0xFFE07A].map { Color(rgb: $0) }
    case .frost: return [0x00A878, 0x00A4BB, 0x217DE7, 0x5645D5].map { Color(rgb: $0) }
    }
  }
  var beam: LinearGradient {
    LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
  }
  var base: Color {
    switch self {
    case .cosmic: return Color(rgb: 0x0D0B17)
    case .earth: return Color(rgb: 0x041718)
    case .obsidian: return Color(rgb: 0x09090B)
    case .frost: return Color(rgb: 0xF7F9FF)
    }
  }
  var glow: Color {
    switch self {
    case .cosmic: return Color(rgb: 0x2E1F57)
    case .earth: return Color(rgb: 0x0D423D)
    case .obsidian: return Color(rgb: 0x262629)
    case .frost: return Color(rgb: 0xDAEDFF)
    }
  }
}
extension Color {
  init(rgb: Int) {
    self.init(
      red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}

struct Toroid: NSViewRepresentable {
  var active: Bool
  var theme: Theme
  func makeNSView(context: Context) -> HaloView {
    HaloView(frame: NSRect(x: 0, y: 0, width: Mini.side, height: Mini.toroidHeight))
  }
  func updateNSView(_ view: HaloView, context: Context) {
    view.configure(theme, active)
  }
  static func dismantleNSView(_ view: HaloView, coordinator: ()) { view.stop() }
}

// Render the wire surface only once. Core Animation moves the cached layer.
final class HaloView: NSView {
  private let ring = CAGradientLayer()
  private static let mesh: CGImage = {
    let ctx = CGContext(
      data: nil, width: Int(Mini.side * 3), height: Int(Mini.toroidHeight * 3), bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 3, y: 3)
    ctx.translateBy(x: Mini.side / 2, y: Mini.toroidHeight / 2)
    for i in 0..<112 {
      let t = Double(i) * Double.pi / 56
      let path = CGMutablePath()
      for j in 0...80 {
        let u = Double(j) * Double.pi / 40
        let a = t + 0.27 * sin(u) + 0.08 * cos(3 * t - u)
        let r = 119 + (31 + 6 * sin(4 * t)) * cos(u)
        let p = CGPoint(x: r * cos(a), y: 0.63 * r * sin(a) + 10 * sin(u + t * 2) + 12 * cos(t))
        if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
      }
      for (width, alpha) in [(2.4, 0.07), (0.62, 0.87)] {
        ctx.addPath(path)
        ctx.setStrokeColor(gray: 1, alpha: alpha)
        ctx.setLineWidth(width)
        ctx.strokePath()
      }
    }
    return ctx.makeImage()!
  }()
  private var theme: Theme?
  var animating: Bool {
    ring.animation(forKey: "transform.scale") != nil && ring.animation(forKey: "opacity") != nil
  }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    let mask = CALayer()
    mask.contents = Self.mesh
    mask.frame = bounds
    ring.mask = mask
    ring.frame = bounds
    ring.startPoint = CGPoint(x: 0, y: 0.35)
    ring.endPoint = CGPoint(x: 1, y: 0.65)
    ring.opacity = 0.17
    layer?.addSublayer(ring)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    ring.frame = bounds
    ring.mask?.frame = ring.bounds
    CATransaction.commit()
  }
  func stop() {
    ring.removeAllAnimations()
  }
  func configure(_ new: Theme, _ active: Bool) {
    if new != theme {
      theme = new
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      ring.colors = new.stops.map { NSColor($0).cgColor }
      CATransaction.commit()
    }
    guard active else {
      stop()
      return
    }
    guard !animating else { return }
    for (key, values) in [
      ("transform.scale", [0.978, 1.055, 1.018, 1.045, 0.978]),
      ("opacity", [0.27, 0.54, 0.39, 0.44, 0.27]),
    ] {
      let pulse = CAKeyframeAnimation(keyPath: key)
      pulse.values = values
      pulse.duration = 3.6
      pulse.calculationMode = .cubic
      pulse.repeatCount = .infinity
      pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
      ring.add(pulse, forKey: key)
    }
  }
}
