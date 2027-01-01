import AppKit

// Pre-rendered template frames stay readable against any menu bar wallpaper.
final class Waveform {
  weak var button: NSStatusBarButton?
  private var timer: Timer?
  private var index = 0
  #if ORBIT_TEST
    var running: Bool { timer != nil }
  #endif
  private let frames: [NSImage] = (0..<16).map { n in
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.setFill()
      for i in 0..<5 {
        let t = Double(n) * Double.pi / 8
        let h = CGFloat([7, 12, 16, 11, 6][i])
        let height =
          n == 0
          ? h : round(3 + (h - 1) * (0.55 + 0.43 * cos(t * Double(2 + i % 3) + Double(i) * 1.7)))
        NSBezierPath(
          roundedRect: NSRect(x: 1 + 3.5 * CGFloat(i), y: 9 - height / 2, width: 2, height: height),
          xRadius: 1, yRadius: 1
        ).fill()
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Orbit music player"
    return image
  }
  func update(_ playing: Bool) {
    let active = playing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if !active {
      timer?.invalidate()
      timer = nil
      button?.image = frames[0]
    } else if timer == nil {
      let beat = Timer(timeInterval: 0.16, repeats: true) { [weak self] _ in
        guard let self = self else { return }
        self.index = self.index % 15 + 1
        self.button?.image = self.frames[self.index]
      }
      beat.tolerance = 0.025
      RunLoop.main.add(beat, forMode: .common)
      timer = beat
    }
  }
}
