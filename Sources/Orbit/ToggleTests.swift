import Cocoa
import JavaScriptCore

// Built in the test configuration only. Use Orbit's own status button to
// exercise the activation path, including focus transitions before a click.
extension Orbit {
  func runToggleTests() {
    var failures = [Int]()
    func check(_ passed: Bool, _ msg: String = "", line: Int = #line) {
      if !passed { failures.append(line) }
    }
    guard let button = item.button else { fatalError("Missing status item") }
    for n in 0..<12 {
      player.pinned = n % 2 == 0
      player.searching = n % 3 == 0
      if n % 2 == 1 { panel.resignKey() }
      check(panel.isVisible, "Focus loss dismissed panel before the click")
      button.performClick(nil)
      check(!panel.isVisible && !player.miniVisible && !player.searching, "Reopened on hide")
      button.performClick(nil)
      check(panel.isVisible && player.miniVisible, "Failed to open")
    }
    player.pinned = false
    let menu = menuContents()
    check(menu.items.first?.title == "Like Song" && !menu.items[0].isEnabled)
    check(menu.item(withTitle: "Color Scheme")?.submenu?.items.count == 4)
    check(
      menu.items.filter { !$0.isSeparatorItem }.map(\.title) == [
        "Like Song", "Reactive Toroid", "Color Scheme", "Audio Output", "Quit",
      ])
    check(menu.items.last?.keyEquivalent == "")
    check(
      menu.item(withTitle: "Audio Output")?.submenu?.items.contains(where: {
        $0.title.hasPrefix("AirPlay")
      }) == false)
    check(NSApp.mainMenu?.items.first?.submenu?.items.first?.keyEquivalent == "")
    check(menu.item(withTitle: "Audio Output")?.submenu != nil)
    let ring = HaloView(frame: NSRect(x: 0, y: 0, width: 360, height: 222))
    ring.configure(.cosmic, true)
    check(ring.animating)
    ring.configure(.cosmic, false)
    check(!ring.animating)
    var sample = Track(
      title: "Demo", artist: "Test", art: "", playing: true, elapsed: 1, duration: 60, ad: false,
      canLike: true, liked: false)
    player.track = sample
    check(wave.running || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    check(menuContents().items[0].isEnabled)
    hide()
    check(!player.polling)
    sample.playing = false
    player.track = sample
    check(!wave.running && !player.polling)
    player.track = nil
    show()
    let js = JSContext()!
    js.evaluateScript(
      """
      const location={origin:'https://music.youtube.com'};
      const navigator={}, v={src:'song',currentTime:2,paused:true,duration:90};
      let clicks=0;
      const like={closest:()=>null,querySelector:()=>null,getAttribute:k=>k==='aria-pressed'?String(clicks%2===1):null,click:()=>clicks++};
      const bar={querySelector:q=>q.includes('button-shape-like')?like:q==='.title'?{textContent:'Demo'}:null};
      const document={addEventListener:()=>{},querySelector:q=>q.startsWith('video')?v:q==='ytmusic-player-bar'?bar:null};
      """)
    js.evaluateScript(
      try! String(
        contentsOf: Bundle.main.url(forResource: "Player", withExtension: "js")!, encoding: .utf8))
    check(
      js.evaluateScript(
        "orbit.snapshot().canLike && orbit.control('like','Demo') && orbit.snapshot().liked && orbit.control('like','Demo') && clicks===1 && !orbit.control('unlike','Other') && orbit.control('unlike','Demo') && clicks===2"
      ).toBool())
    panel.title =
      failures.isEmpty
      ? "Orbit · 24 toggles, menu, Like, motion checks passed" : "Failures \(failures)"
  }
}
