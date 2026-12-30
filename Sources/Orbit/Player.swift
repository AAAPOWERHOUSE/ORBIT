import Cocoa
import SwiftUI
import WebKit

struct Track: Decodable, Equatable {
  var title, artist, art: String
  var playing: Bool
  var elapsed, duration: Double
  var ad, canLike, liked: Bool
}

final class PlaybackListener: NSObject, WKScriptMessageHandler {
  weak var player: Player?
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame,
      message.frameInfo.securityOrigin.host == "music.youtube.com"
    else { return }
    player?.refresh()
  }
}

final class Player: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
  static let home = URL(string: "https://music.youtube.com/")!
  let web: WKWebView
  weak var halo: HaloView?
  var stateChanged: ((Bool) -> Void)?
  var themeChanged: (() -> Void)?
  @Published var theme =
    Theme(rawValue: UserDefaults.standard.string(forKey: "palette") ?? "") ?? .cosmic
  {
    didSet {
      UserDefaults.standard.set(theme.rawValue, forKey: "palette")
      themeChanged?()
    }
  }
  @Published var reactive = UserDefaults.standard.object(forKey: "toroid") as? Bool ?? true {
    didSet {
      if !reactive { halo?.stop() }
      UserDefaults.standard.set(reactive, forKey: "toroid")
    }
  }
  @Published var focusRequest = 0
  @Published var track: Track? {
    didSet {
      if oldValue?.playing != track?.playing {
        let active = track?.playing == true
        if !active { halo?.stop() }
        stateChanged?(active)
        schedule()
      }
    }
  }
  @Published var cover: NSImage?
  @Published var error: String?
  @Published var loading = false
  @Published var pinned = false
  @Published var searching = false
  @Published var notice: String?
  var openWindow: (() -> Void)?
  @Published var miniVisible = false {
    didSet {
      schedule()
      if miniVisible { refresh() } else { halo?.stop() }
    }
  }
  var polling: Bool { timer?.isValid == true }
  private var needsRefresh = false
  private var timer: Timer?
  private var observers = [NSKeyValueObservation]()
  private var busy = false
  private var currentArt = ""
  private var imageTask: URLSessionDataTask?
  private let images = URLSession(configuration: .ephemeral)
  private var messageExpiry: DispatchWorkItem?

  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    // Standalone WKWebView omits the Safari version tokens required by Music.
    let version =
      Bundle(path: "/Applications/Safari.app")?.object(
        forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "18.0"
    config.applicationNameForUserAgent = "Version/\(version) Safari/605.1.15"
    config.mediaTypesRequiringUserActionForPlayback = []
    config.preferences.isElementFullscreenEnabled = true
    config.preferences.inactiveSchedulingPolicy = .throttle
    let url = Bundle.main.url(forResource: "Player", withExtension: "js")!
    let script = try! String(contentsOf: url, encoding: .utf8)
    config.userContentController.addUserScript(
      WKUserScript(
        source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)
    )
    let listener = PlaybackListener()
    config.userContentController.add(listener, contentWorld: .defaultClient, name: "orbitState")
    web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1050, height: 700), configuration: config)
    super.init()
    listener.player = self
    web.navigationDelegate = self
    web.uiDelegate = self
    web.allowsBackForwardNavigationGestures = true
    web.underPageBackgroundColor = .black
    observers = [
      web.observe(\.isLoading, options: [.new]) { [weak self] w, _ in self?.loading = w.isLoading }
    ]
  }
  func browse(_ path: String? = nil) {
    openWindow?()
    if let path = path {
      load(Player.home.appendingPathComponent(path))
    } else if web.url == nil {
      load(Player.home)
    } else if error != nil {
      reload()
    }
  }
  func search(_ terms: String) {
    let query = terms.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else {
      browse()
      return
    }
    if let link = URLComponents(string: query), link.scheme == "https",
      link.host == "music.youtube.com",
      link.user == nil, link.password == nil, link.port == nil, link.path == "/watch",
      let url = link.url, link.queryItems?.contains(where: { $0.name == "v" }) == true
    {
      openWindow?()
      load(url)
      return
    }
    var c = URLComponents(
      url: Player.home.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
    c.queryItems = [URLQueryItem(name: "q", value: query)]
    c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    let target = c.url!
    guard let current = track, web.url?.host == "music.youtube.com" else {
      openWindow?()
      load(target)
      return
    }
    if current.playing {
      navigateSearch(target, query)
    } else {
      web.evaluateJavaScript("globalThis.orbit?.holdPause()", in: nil, in: .defaultClient) {
        [weak self] _ in
        self?.navigateSearch(target, query)
      }
    }
  }
  private func navigateSearch(_ url: URL, _ query: String) {
    openWindow?()
    let origin = web.url
    // Dispatch the same navigation request as the music site's search list.
    // Avoid a document reload so playback and the queue survive.
    let script = """
      const app=document.querySelector('ytmusic-app');
      if (!app) return false;
      const endpoint={searchEndpoint:{query},commandMetadata:{webCommandMetadata:{
          url:'/search?q='+encodeURIComponent(query),webPageType:'WEB_PAGE_TYPE_SEARCH'
      }}};
      app.dispatchEvent(new CustomEvent('yt-navigate',{bubbles:true,composed:true,detail:{endpoint}}));
      return true;
      """
    web.callAsyncJavaScript(script, arguments: ["query": query], in: nil, in: .page) {
      [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
        guard let self = self, let current = self.web.url, current.host == "music.youtube.com"
        else { return }
        let currentQuery = URLComponents(url: current, resolvingAgainstBaseURL: false)?.queryItems?
          .first(where: { $0.name == "q" })?.value
        if current.path == "/search",
          currentQuery == query || currentQuery?.replacingOccurrences(of: "+", with: " ") == query
        {
          return
        }
        guard current == origin else { return }
        let fallback = """
          const input=document.querySelector('ytmusic-search-box input, input#input');
          if (!input) return false;
          input.focus();
          input.value=query;
          input.dispatchEvent(new Event('input',{bubbles:true,composed:true}));
          return true;
          """
        self.web.callAsyncJavaScript(
          fallback, arguments: ["query": query], in: nil, in: .defaultClient
        ) { [weak self] result in
          if case .success(let ok) = result, ok as? Bool == true { return }
          self?.load(url)
        }
      }
    }
  }
  func openTrack(artist: Bool) {
    guard let item = track, !item.ad, web.url?.host == "music.youtube.com" else {
      browse()
      return
    }
    if !item.playing {
      web.evaluateJavaScript("globalThis.orbit?.holdPause()", in: nil, in: .defaultClient) {
        [weak self] _ in
        self?.navigateToTrack(item, artist: artist)
      }
    } else {
      navigateToTrack(item, artist: artist)
    }
  }
  private func navigateToTrack(_ item: Track, artist: Bool) {
    openWindow?()
    let script = """
      const bar=globalThis.orbit?.bar();
      if (!bar) return false;
      if (artist) {
          const links = Array.from(bar.querySelectorAll('a'));
          const link = links.find(a => /[/](channel|artist)[/]|[/]browse[/]UC/.test(a.href)) ||
              links.find(a => a.textContent.trim() === name && !a.href.includes('MPRE')) ||
              bar.querySelector('.byline a, yt-formatted-string a');
          if (!link) return false;
          link.click();
          return true;
      }
      if (location.pathname==='/watch') return true;
      const target=bar.querySelector('[aria-label="Open player page" i], .thumbnail-image-wrapper, .middle-controls .title, .title');
      if (!target) return false;
      target.click();
      return true;
      """
    web.callAsyncJavaScript(
      script, arguments: ["artist": artist, "name": item.artist], in: nil, in: .defaultClient
    ) { [weak self] result in
      guard let self = self else { return }
      if artist {
        if case .success(let ok) = result, ok as? Bool == true { return }
        self.search(item.artist)
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
          self?.ensureSongPage(item)
        }
      }
    }
  }
  private func ensureSongPage(_ item: Track) {
    guard web.url?.host == "music.youtube.com", web.url?.path != "/watch",
      track?.title == item.title
    else { return }
    let script = "document.querySelector('#movie_player')?.getVideoData?.()?.video_id"
    web.evaluateJavaScript(script) { [weak self] result, _ in
      guard let self = self, self.web.url?.host == "music.youtube.com" else { return }
      if let id = result as? String,
        id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil
      {
        self.load(URL(string: "https://music.youtube.com/watch?v=\(id)")!)
      } else {
        self.search(item.title + " " + item.artist)
      }
    }
  }
  func load(_ url: URL) {
    error = nil
    web.load(URLRequest(url: url))
  }
  func reload() {
    error = nil
    if web.url != nil { web.reload() } else { load(Player.home) }
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard action.targetFrame?.isMainFrame != false, let url = action.request.url else {
      decisionHandler(.allow)
      return
    }
    let host = url.host?.lowercased() ?? ""
    let trusted = [
      "music.youtube.com", "www.youtube.com", "youtube.com", "consent.youtube.com",
      "accounts.google.com", "accounts.youtube.com", "consent.google.com", "gds.google.com",
    ].contains(host)
    if url.scheme == "https", trusted {
      if action.targetFrame == nil {
        decisionHandler(.cancel)
        webView.load(action.request)
        return
      }
      decisionHandler(.allow)
    } else {
      decisionHandler(.cancel)
      if action.navigationType == .linkActivated, ["https", "http"].contains(url.scheme ?? "") {
        NSWorkspace.shared.open(url)
      }
    }
  }
  func webView(_ w: WKWebView, didStartProvisionalNavigation nav: WKNavigation!) { error = nil }
  func webView(_ w: WKWebView, didCommit nav: WKNavigation!) {
    track = nil
    artwork("")
  }
  func webView(_ w: WKWebView, didFinish nav: WKNavigation!) {
    error = nil
    refresh()
    schedule()
  }
  func webView(_ w: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError e: Error)
  { fail(e) }
  func webView(_ w: WKWebView, didFail nav: WKNavigation!, withError e: Error) { fail(e) }
  func fail(_ e: Error) {
    let n = e as NSError
    if n.code != NSURLErrorCancelled && !(n.domain == "WebKitErrorDomain" && n.code == 102) {
      error = n.localizedDescription
    }
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    track = nil
    busy = false
    error = "The music page stopped responding."
  }
  func schedule() {
    timer?.invalidate()
    timer = nil
    guard track?.playing == true, miniVisible, web.url?.host == "music.youtube.com" else { return }
    let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.refresh() }
    t.tolerance = 0.1
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }
  func refresh() {
    guard web.url?.host == "music.youtube.com" else { return }
    if busy {
      needsRefresh = true
      return
    }
    busy = true
    web.evaluateJavaScript("globalThis.orbit?.snapshot() ?? null", in: nil, in: .defaultClient) {
      [weak self] result in
      guard let self = self else { return }
      self.busy = false
      defer {
        if self.needsRefresh {
          self.needsRefresh = false
          self.refresh()
        }
      }
      guard case .success(let obj) = result else { return }
      var item: Track?
      if let dict = obj as? [String: Any],
        let data = try? JSONSerialization.data(withJSONObject: dict)
      {
        item = try? JSONDecoder().decode(Track.self, from: data)
      }
      if self.track != item { self.track = item }
      self.artwork(item?.art ?? "")
    }
  }
  func artwork(_ src: String) {
    guard currentArt != src else { return }
    currentArt = src
    imageTask?.cancel()
    cover = nil
    guard let url = URL(string: src), url.scheme == "https", let host = url.host,
      host.hasSuffix(".googleusercontent.com") || host.hasSuffix(".ytimg.com")
        || host.hasSuffix(".ggpht.com")
    else { return }
    imageTask = images.dataTask(with: url) { [weak self] data, response, _ in
      guard let data = data, data.count < 12_000_000,
        response?.mimeType?.hasPrefix("image/") == true
      else { return }
      DispatchQueue.main.async {
        if self?.currentArt == src { self?.cover = NSImage(data: data) }
      }
    }
    imageTask?.resume()
  }
  func rate(_ expected: Track) {
    guard let current = track, current.title == expected.title, current.artist == expected.artist,
      current.canLike, !current.ad
    else { return }
    let action = expected.liked ? "unlike" : "like"
    web.callAsyncJavaScript(
      "return globalThis.orbit?.control(action, title) ?? false",
      arguments: ["action": action, "title": expected.title], in: nil, in: .defaultClient
    ) { [weak self] result in
      if case .success(let ok) = result, ok as? Bool == true {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak self] in self?.refresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.65) { [weak self] in
          if let self = self, self.track?.title == expected.title,
            self.track?.liked == expected.liked
          {
            self.message("Check your YouTube Music sign-in")
          }
        }
      } else {
        self?.message("Like unavailable for this song")
      }
    }
  }
  func adjustVolume(_ amount: Double) {
    guard track != nil, web.url?.host == "music.youtube.com" else { return }
    let script = """
      const p=document.querySelector('#movie_player');
      const v=document.querySelector('video.html5-main-video,video,audio');
      if (!v) return;
      const level=Math.round(Math.min(100,Math.max(0,(p?.getVolume?.() ?? v.volume*100)+delta)));
      if (p?.setVolume) {
          p.setVolume(level);
          if (level>0 && delta>0) p.unMute?.();
      } else {
          v.volume=level/100;
          if (level>0 && delta>0) v.muted=false;
      }
      return level;
      """
    web.callAsyncJavaScript(script, arguments: ["delta": amount], in: nil, in: .page) {
      [weak self] result in
      if case .success(let number) = result, let percent = number as? Int, self?.miniVisible == true
      {
        self?.message("Volume  \(percent)%", duration: 0.85)
      }
    }
  }
  func control(_ name: String, _ value: Double = 0) {
    guard track != nil, value.isFinite else { return }
    web.callAsyncJavaScript(
      "return globalThis.orbit?.control(action, value) ?? false",
      arguments: ["action": name, "value": value], in: nil, in: .defaultClient
    ) { [weak self] result in
      if case .success(let v) = result, v as? Bool == true {
        self?.refresh()
      } else {
        self?.message("Control unavailable on this track")
      }
    }
  }
  func message(_ s: String, duration: Double = 2.2) {
    messageExpiry?.cancel()
    notice = s
    let task = DispatchWorkItem { [weak self] in self?.notice = nil }
    messageExpiry = task
    DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: task)
  }
}
