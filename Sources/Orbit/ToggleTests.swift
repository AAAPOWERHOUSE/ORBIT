#if ORBIT_TEST
  import Cocoa
  import JavaScriptCore

  private final class FailedDownload: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
      client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }
    override func stopLoading() {}
  }

  extension Orbit {
    @MainActor func runToggleTests() async {
      var failures = [Int]()
      var count = 0
      func check(_ passed: Bool, _ message: String, line: Int = #line) {
        count += 1
        if !passed {
          failures.append(line)
          print("FAIL line \(line) — \(message)")
        }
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
      check(
        menu.items.filter { !$0.isSeparatorItem }.map(\.title) == [
          "Like Song", "Color Scheme", "Quit",
        ], "Unexpected menu items")
      check(menu.items.first?.isEnabled == false, "Like must be disabled without a song")
      check(
        menu.items.last?.keyEquivalent == ""
          && NSApp.mainMenu?.items.first?.submenu?.items.first?.keyEquivalent == "",
        "Quit must have no shortcut")
      let themes = menu.item(withTitle: "Color Scheme")?.submenu?.items ?? []
      check(
        themes.count == 4 && themes.map(\.title) == Theme.allCases.map(\.displayName),
        "Missing themes")
      let suite = "OrbitTests-" + UUID().uuidString
      let defaults = UserDefaults(suiteName: suite)!
      let original = player.theme
      for (entry, theme) in zip(themes, Theme.allCases) {
        defaults.removeObject(forKey: "themeID")
        defaults.set(theme.displayName, forKey: "palette")
        check(
          Theme.saved(in: defaults) == theme
            && defaults.string(forKey: "themeID") == theme.rawValue, "Theme migration failed")
        chooseTheme(entry)
        check(player.theme == theme && theme.stops.count == 4, "Theme selection or stops incorrect")
        check(
          browser.backgroundColor == NSColor(theme.base),
          "Full window background differs from theme")
      }
      player.theme = original
      defaults.removePersistentDomain(forName: suite)

      let toroid = HaloView(frame: NSRect(x: 0, y: 0, width: Mini.side, height: Mini.toroidHeight))
      toroid.configure(.cosmic, true)
      check(toroid.animating, "Toroid failed to start")
      toroid.layer?.sublayers?.first?.removeAnimation(forKey: "opacity")
      check(!toroid.animating, "Missing animation was not detected")
      toroid.configure(.cosmic, true)
      check(toroid.animating, "Lost animation was not restored")
      for _ in 0..<8 {
        toroid.configure(.cosmic, false)
        toroid.configure(.cosmic, true)
      }
      check(toroid.animating, "Rapid pause and resume froze the toroid")
      toroid.configure(.cosmic, false)
      check(!toroid.animating, "Toroid did not stop")

      var sample = Track(
        title: "Demo", artist: "Test", art: "", playing: true, elapsed: 1, duration: 60, ad: false,
        canLike: true, liked: false)
      player.track = sample
      check(
        wave.running || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
        "Inactive waveform during playback")
      check(menuContents().items[0].isEnabled, "Like unavailable during playback")
      sample.liked = true
      player.track = sample
      check(menuContents().items[0].title == "Unlike Song", "Liked track still says Like Song")
      hide()
      check(!player.polling, "Polling while hidden")
      sample.playing = false
      player.track = sample
      check(!wave.running && !player.polling, "Active while paused")
      player.track = nil
      show()

      let music = MusicSite.home
      let login = URL(string: "https://accounts.google.com/signin")!
      let school = URL(string: "https://login.example.edu/auth")!
      func route(
        _ target: URL, from source: URL = MusicSite.home, approved: Set<String> = [],
        link: Bool = false
      ) -> MusicSite.Destination {
        MusicSite.destination(target, from: source, approved: approved, link: link)
      }
      check(route(login) == .trusted && route(music) == .trusted, "Music or Google blocked")
      check(route(school, from: login) == .confirm("login.example.edu"), "No school sign-in prompt")
      check(
        route(school, from: login, approved: ["login.example.edu"]) == .trusted, "Approval ignored")
      check(MusicSite.endsSignIn(music) && !MusicSite.endsSignIn(school), "Wrong sign-in lifetime")
      check(
        route(URL(string: "https://accounts.google.co.uk/")!) == .confirm("accounts.google.co.uk"),
        "Country redirect failed silently")
      check(
        route(school, link: true) == .external && route(school) == .blocked,
        "Unexpected automatic external navigation")
      for address in [
        "http://music.youtube.com", "https://music.youtube.com.example.org",
        "https://accounts.google.com.example.org",
        "https://guest@music.youtube.com", "https://music.youtube.com:8443", "file:///tmp/example",
      ] {
        check(route(URL(string: address)!) == .blocked, "Untrusted address passed filtering")
      }
      check(MusicSite.searchURL("  ") == music, "Blank search should open home")
      let query = "C++ & café #1"
      let result = MusicSite.searchURL("  " + query + "\n")
      check(
        result.path == "/search" && result.absoluteString.contains("%2B")
          && URLComponents(url: result, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
            == query,
        "Search encoding failed")
      let watch = music.appendingPathComponent("watch").appending(queryItems: [
        URLQueryItem(name: "v", value: "fixture")
      ])
      check(MusicSite.searchURL(watch.absoluteString) == watch, "Valid watch URL became a search")
      check(
        MusicSite.searchURL("https://example.org/watch?v=fixture").path == "/search",
        "External watch link opened directly")

      let js = JSContext()!
      js.exceptionHandler = { _, error in print("JavaScript error", error?.toString() ?? "unknown")
      }
      js.evaluateScript(
        """
        const location = { origin: '\(music.absoluteString.dropLast())' };
        const navigator = { mediaSession: { metadata: { title: 'Demo', artist: 'Test', artwork: [
          { sizes: '512x512', src: 'medium' }, { sizes: '2048x2048', src: 'large' }
        ] } } };
        const v = { src: 'song', currentTime: 2, paused: true, duration: 90, volume: 0.4, readyState: 4 };
        const other = { volume: 0.2 };
        let clicks = 0, next = 0, previous = 0, ad = false;
        const like = { closest: () => null, querySelector: () => null,
          getAttribute: k => k === 'aria-pressed' ? String(clicks % 2 === 1) : null, click: () => clicks++ };
        const transport = click => ({ click, getAttribute: () => null });
        const player = { querySelector: q => {
          if (q.includes('button-shape-like')) return like;
          if (q.includes('title="Next"')) return transport(() => next++);
          if (q.includes('title="Previous"')) return transport(() => previous++);
          return null;
        } };
        const document = { addEventListener() {}, querySelector: q => {
          if (q === 'video.html5-main-video') return v;
          if (q === 'ytmusic-player-bar') return player;
          if (q.includes('ad-showing')) return ad;
          return q.includes('video') ? other : null;
        } };
        """)
      js.evaluateScript(
        try! String(
          contentsOf: Bundle.main.url(forResource: "Player", withExtension: "js")!, encoding: .utf8)
      )
      func testJS(_ code: String, line: Int = #line) {
        check(js.evaluateScript(code)?.toBool() == true, code, line: line)
      }
      testJS("orbit.snapshot().art === 'medium' && orbit.snapshot().canLike")
      testJS(
        "orbit.control('like','Demo','Test') && orbit.snapshot().liked && orbit.control('like','Demo','Test') && clicks === 1"
      )
      testJS(
        "!orbit.control('unlike','Other','Test') && !orbit.control('unlike','Demo','Other') && orbit.control('unlike','Demo','Test') && clicks === 2"
      )
      testJS("orbit.control('next') && orbit.control('previous') && next === 1 && previous === 1")
      testJS("orbit.volume(10) === 50 && v.volume === 0.5 && other.volume === 0.2")
      testJS("v.paused = false; orbit.snapshot().playing")
      testJS("ad = true; !orbit.control('next') && !orbit.control('like','Demo','Test')")

      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [FailedDownload.self]
      let isolated = Player(images: URLSession(configuration: config))
      let data = try! Data(
        contentsOf: Bundle.main.url(forResource: "Nebula", withExtension: "png")!)
      isolated.cover = Artwork(data: data)
      check(
        isolated.cover?.backdrop != nil
          && (isolated.cover?.image.size.width ?? .infinity) <= Mini.coverSide * 2,
        "Artwork resize or blur failed")
      isolated.artwork("https://i.ytimg.com/fixture.jpg")
      check(isolated.cover != nil, "Cover flashed blank during download")
      let deadline = Date().addingTimeInterval(3)
      while isolated.cover != nil && Date() < deadline {
        try? await Task.sleep(nanoseconds: 20_000_000)
      }
      check(isolated.cover == nil, "Failed download left stale artwork")
      panel.title = failures.isEmpty ? "Orbit · \(count) checks passed" : "Failures \(failures)"
      print(panel.title)
      fflush(stdout)
      if CommandLine.arguments.contains("--exit-after-tests") { exit(failures.isEmpty ? 0 : 1) }
    }
  }
#endif
