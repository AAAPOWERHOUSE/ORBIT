import CoreGraphics
import Foundation
import ImageIO

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
  CGColor(colorSpace: rgb, components: [r, g, b, a])!
}
let tau = Double.pi * 2
func draw(_ size: Int, _ icon: Bool, _ file: String) {
  let height = icon ? size : Int(Double(size) * 0.625)
  let c = CGContext(
    data: nil, width: size, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let scale = Double(size) / 360.0
  c.scaleBy(x: scale, y: scale)
  c.translateBy(x: 180, y: Double(height) * 0.5 / scale)
  func glow(_ x: Double, _ y: Double, _ r: Double, _ col: CGColor) {
    let point = CGPoint(x: x, y: y)
    let g = CGGradient(
      colorsSpace: rgb, colors: [col, col.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(
      g, startCenter: point, startRadius: 0, endCenter: point, endRadius: r, options: [])
  }
  func dot(_ x: Double, _ y: Double, _ r: Double, _ col: CGColor) {
    c.setFillColor(col)
    c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
  }
  if icon {
    let path = CGPath(
      roundedRect: CGRect(x: -149, y: -149, width: 298, height: 298), cornerWidth: 66,
      cornerHeight: 66, transform: nil)
    c.setShadow(offset: CGSize(width: 0, height: -5), blur: 9, color: color(0, 0, 0, 0.36))
    c.addPath(path)
    c.setFillColor(color(0.038, 0.028, 0.105))
    c.fillPath()
    c.setShadow(offset: .zero, blur: 0, color: nil)
    c.addPath(path)
    c.clip()
    c.addPath(path)
    c.setLineWidth(3)
    c.setStrokeColor(color(0.72, 0.6, 1, 0.36))
    c.strokePath()
    c.scaleBy(x: 1.26, y: 1.26)
  }
  c.setBlendMode(.plusLighter)
  glow(-45, 20, 112, color(0.16, 0.12, 0.8, 0.58))
  glow(32, -15, 119, color(0.47, 0.06, 0.68, 0.61))
  glow(72, 21, 72, color(0.77, 0.14, 0.34, 0.42))
  if !icon {
    var seed: UInt64 = 4639
    func rnd() -> Double {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1
      return Double(seed >> 32) / 4_294_967_296
    }
    for _ in 0..<285 {
      let x = rnd() * 340 - 170
      let y = rnd() * 212 - 106
      let fade = (1 - pow(x / 175, 6)) * (1 - pow(y / 110, 6))
      dot(x, y, 0.23 + pow(rnd(), 5) * 0.72, color(0.74, 0.79, 1, fade * rnd() * 0.78))
    }
    for i in 0...1 {
      c.saveGState()
      c.rotate(by: 0.33 + Double(i) * 0.1)
      let r = 151 - Double(i) * 22
      c.setStrokeColor(color(0.72, 0.74, 1, 0.29))
      c.setLineWidth(0.45)
      c.strokeEllipse(in: CGRect(x: -r, y: -41, width: 2 * r, height: 82))
      let a = i == 0 ? 3.39 : 0.61
      let x = r * cos(a)
      let y = 41 * sin(a)
      glow(x, y, 9, color(0.6, 0.5, 1, 0.8))
      dot(x, y, 1.65, color(0.9, 0.85, 1))
      c.restoreGState()
    }
  }
  let n = icon ? 58 : 134
  for k in 0..<n {
    let t = Double(k) / Double(n) * tau
    let a = (cos(t - 0.12) + 1) / 2
    let b = pow((cos(t + 2.91) + 1) / 2, 6)
    let hot = pow((cos(t - 0.38) + 1) / 2, 8)
    let col = color(0.32 + 0.68 * a, 0.22 + 0.48 * b + 0.18 * hot, 1 - 0.52 * hot)
    let path = CGMutablePath()
    for j in 0...108 {
      let u = Double(j) / 108 * tau
      let waves = sin(t * 3 + 0.5)
      let r = 61 + 5 * waves + (22 + 7 * waves) * cos(u)
      let angle = t + 0.30 * sin(u) + 0.1 * cos(t * 2 + u)
      let x = r * cos(angle) * 1.08
      let y = r * sin(angle) * 0.91 + 10 * sin(2 * t + u + 1.4)
      let p = CGPoint(x: x, y: y)
      if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    for (width, alpha) in (icon ? [(6.0, 0.084), (2.05, 0.68)] : [(3.5, 0.032), (0.63, 0.68)]) {
      c.setLineWidth(width)
      c.setStrokeColor(col.copy(alpha: alpha)!)
      c.addPath(path)
      c.strokePath()
    }
  }
  if icon {
    c.setFillColor(color(1, 1, 1))
    c.move(to: CGPoint(x: -12, y: -21))
    c.addLine(to: CGPoint(x: 22, y: 0))
    c.addLine(to: CGPoint(x: -12, y: 21))
    c.closePath()
    c.fillPath()
  }
  let dest = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: file) as CFURL, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, c.makeImage()!, nil)
  precondition(CGImageDestinationFinalize(dest))
}
draw(1080, false, "Assets/Nebula.png")
for sz in [16, 32, 128, 256, 512] {
  draw(sz, true, "Assets/Orbit.iconset/icon_\(sz)x\(sz).png")
  draw(sz * 2, true, "Assets/Orbit.iconset/icon_\(sz)x\(sz)@2x.png")
}

func big(_ n: Int) -> Data {
  var bytes = UInt32(n).bigEndian
  return withUnsafeBytes(of: &bytes) { Data($0) }
}
var chunks = Data()
for (tag, res) in [
  ("icp4", "16x16"), ("icp5", "32x32"), ("icp6", "32x32@2x"), ("ic07", "128x128"),
  ("ic08", "256x256"), ("ic09", "512x512"), ("ic10", "512x512@2x"), ("ic11", "16x16@2x"),
  ("ic12", "32x32@2x"), ("ic13", "128x128@2x"), ("ic14", "256x256@2x"),
] {
  let bytes = try Data(contentsOf: URL(fileURLWithPath: "Assets/Orbit.iconset/icon_\(res).png"))
  chunks += Data(tag.utf8) + big(bytes.count + 8) + bytes
}
try (Data("icns".utf8) + big(chunks.count + 8) + chunks).write(
  to: URL(fileURLWithPath: "Assets/Orbit.icns"))
