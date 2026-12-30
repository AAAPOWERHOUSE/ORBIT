import AppKit
import QuartzCore
import SwiftUI

enum Theme: String, CaseIterable {
  case cosmic = "Cosmic Purple"
  case earth = "Earthly Green"
  case obsidian = "Obsidian Dark"
  case frost = "Frosted Light"
  var light: Bool { self == .frost }
  var text: Color { light ? Color(rgb: 0x15243D) : .white }
  var muted: Color {
    switch self {
    case .cosmic: return Color(red: 0.71, green: 0.69, blue: 0.83)
    case .earth: return Color(rgb: 0xB3DCD7)
    case .obsidian: return Color(rgb: 0xD1CCCA)
    case .frost: return Color(rgb: 0x425978)
    }
  }
  var accent: Color {
    switch self {
    case .cosmic: return Color(red: 0.73, green: 0.64, blue: 1)
    case .earth: return Color(rgb: 0x5AECBC)
    case .obsidian: return Color(rgb: 0xFFAB58)
    case .frost: return Color(rgb: 0x3259D0)
    }
  }
  var stops: [Color] {
    switch self {
    case .cosmic:
      return [
        Color(red: 0.48, green: 0.69, blue: 1), accent, Color(red: 1, green: 0.58, blue: 0.84),
      ]
    case .earth: return [0x9ADDFF, 0x428AFF, 0x17DDD4, 0x5CEE93].map { Color(rgb: $0) }
    case .obsidian: return [0xFF4149, 0xFF822C, 0xFFD753].map { Color(rgb: $0) }
    case .frost: return [0x00A4BB, 0x217DE7, 0x5645D5].map { Color(rgb: $0) }
    }
  }
  var beam: LinearGradient {
    LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
  }
  var base: Color {
    switch self {
    case .cosmic: return Color(red: 0.05, green: 0.044, blue: 0.092)
    case .earth: return Color(rgb: 0x041718)
    case .obsidian: return Color(rgb: 0x09090B)
    case .frost: return Color(rgb: 0xF7F9FF)
    }
  }
  var glow: Color {
    switch self {
    case .cosmic: return Color(red: 0.18, green: 0.12, blue: 0.34)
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
  let player: Player
  var active: Bool
  var theme: Theme
  func makeNSView(context: Context) -> HaloView {
    HaloView(frame: NSRect(x: 0, y: 0, width: 360, height: 222))
  }
  func updateNSView(_ view: HaloView, context: Context) {
    player.halo = view
    view.configure(theme, active)
  }
  static func dismantleNSView(_ view: HaloView, coordinator: ()) { view.stop() }
}

// Render the wire surface only once. Core Animation moves the cached layer.
final class HaloView: NSView {
  private let ring = CAGradientLayer()
  private static let mesh: CGImage = {
    let ctx = CGContext(
      data: nil, width: 1080, height: 666, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 3, y: 3)
    ctx.translateBy(x: 180, y: 111)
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
  private(set) var animating = false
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
    animating = false
  }
  func configure(_ new: Theme, _ active: Bool) {
    if new != theme {
      theme = new
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      ring.colors = new.stops.map { NSColor($0).cgColor }
      CATransaction.commit()
    }
    guard active != animating else { return }
    guard active else {
      stop()
      return
    }
    animating = true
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
