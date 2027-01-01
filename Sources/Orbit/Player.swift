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
      message.frameInfo.securityOrigin.host == MusicSite.host,
      message.frameInfo.securityOrigin.protocol == "https"
    else { return }
    player?.refresh()
  }
}

final class Player: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
  let web: WKWebView
  private var isOnMusic: Bool { MusicSite.secureHost(web.url) == MusicSite.host }
  private var signInHosts = Set<String>()
  var artworkFrame: CGRect = .zero
  var stateChanged: ((Bool) -> Void)?
  var themeChanged: (() -> Void)?
  @Published var theme = Theme.saved(in: .standard) {
    didSet {
      UserDefaults.standard.set(theme.rawValue, forKey: "themeID")
      themeChanged?()
    }
  }
  @Published var track: Track? {
    didSet {
      if oldValue?.playing != track?.playing {
        let active = track?.playing == true
        stateChanged?(active)
        schedule()
      }
    }
  }
  @Published var cover: Artwork?
  @Published var error: String?
  @Published var loading = false
  @Published var pinned = false
  @Published var searching = false
  @Published var notice: String?
  var openWindow: (() -> Void)?
  @Published var miniVisible = false {
    didSet {
      schedule()
      // Keep hidden WebKit responsive to visible controls, but permit
      // throttling when the mini player is tucked away.
      web.configuration.preferences.inactiveSchedulingPolicy = miniVisible ? .none : .throttle
      if miniVisible { refresh() }
    }
  }
  #if ORBIT_TEST
    var polling: Bool { timer?.isValid == true }
  #endif
  private var needsRefresh = false
  private var timer: Timer?
  private var observers = [NSKeyValueObservation]()
  private var busy = false
  private var artworkRequest = UUID()
  private var currentArt = ""
  private var imageTask: URLSessionDataTask?
  private let images: URLSession
  private var messageExpiry: DispatchWorkItem?

  init(images: URLSession = URLSession(configuration: .ephemeral)) {
    self.images = images
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    // Standalone WKWebView omits the Safari version tokens required by Music.
    let version =
      Bundle(path: "/Applications/Safari.app")?.object(
        forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "18.0"
    config.applicationNameForUserAgent = "Version/\(version) Safari/605.1.15"
    config.mediaTypesRequiringUserActionForPlayback = []
    config.preferences.isElementFullscreenEnabled = true
    config.preferences.inactiveSchedulingPolicy = .none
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
    observers = [
      web.observe(\.isLoading, options: [.new]) { [weak self] w, _ in self?.loading = w.isLoading }
    ]
  }
  func browse(_ path: String? = nil) {
    openWindow?()
    if let path = path {
      load(MusicSite.home.appendingPathComponent(path))
    } else if web.url == nil {
      load(MusicSite.home)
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
    let target = MusicSite.searchURL(query)
    guard target.path == "/search", let current = track, isOnMusic else {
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
    guard isOnMusic else { return }
    let origin = web.url
    // Dispatch the same navigation request as the music site's search list.
    // Avoid a document reload so playback and the queue survive.
    let script = """
      const app = document.querySelector('ytmusic-app');
      if (!app) return false;
      const endpoint = {
        searchEndpoint: { query },
        commandMetadata: {
          webCommandMetadata: {
            url: '/search?q=' + encodeURIComponent(query),
            webPageType: 'WEB_PAGE_TYPE_SEARCH'
          }
        }
      };
      app.dispatchEvent(new CustomEvent('yt-navigate', {
        bubbles: true, composed: true, detail: { endpoint }
      }));
      return true;
      """
    web.callAsyncJavaScript(script, arguments: ["query": query], in: nil, in: .page) {
      [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
        guard let self = self, let current = self.web.url, self.isOnMusic
        else { return }
        let currentQuery = URLComponents(url: current, resolvingAgainstBaseURL: false)?.queryItems?
          .first(where: { $0.name == "q" })?.value
        if current.path == "/search",
          currentQuery == query || currentQuery?.replacingOccurrences(of: "+", with: " ") == query
        {
          return
        }
        guard current == origin else { return }
        // A filled search box alone does not submit the search. If the
        // internal navigation event stopped working, open the results URL.
        self.load(url)
      }
    }
  }
  func openTrack(artist: Bool) {
    guard let item = track, !item.ad, isOnMusic else {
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
    guard isOnMusic, web.url?.path != "/watch",
      track?.title == item.title
    else { return }
    let script = "document.querySelector('#movie_player')?.getVideoData?.()?.video_id"
    web.evaluateJavaScript(script) { [weak self] result, _ in
      guard let self = self, self.isOnMusic else { return }
      if let id = result as? String,
        id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil
      {
        self.load(
          MusicSite.home.appendingPathComponent("watch").appending(queryItems: [
            URLQueryItem(name: "v", value: id)
          ]))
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
    if web.url != nil { web.reload() } else { load(MusicSite.home) }
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard action.targetFrame?.isMainFrame != false, let url = action.request.url else {
      decisionHandler(.allow)
      return
    }
    let destination = MusicSite.destination(
      url, from: webView.url, approved: signInHosts,
      link: action.navigationType == .linkActivated)
    switch destination {
    case .trusted: break
    case .external:
      decisionHandler(.cancel)
      NSWorkspace.shared.open(url)
      return
    case .blocked:
      decisionHandler(.cancel)
      error =
        "Orbit blocked a redirect to " + (url.host ?? "an unsupported address")
        + ". Return to Music home or check your sign-in provider."
      return
    case .confirm(let host):
      let prompt = NSAlert()
      prompt.messageText = "Continue sign-in on " + host + "?"
      prompt.informativeText =
        "Only continue if you recognize this address as your sign-in provider. Orbit will allow this site until you return to YouTube Music."
      prompt.addButton(withTitle: "Cancel")
      prompt.addButton(withTitle: "Continue")
      guard prompt.runModal() == .alertSecondButtonReturn else {
        decisionHandler(.cancel)
        error = "Sign-in was canceled. Return to Music home to continue."
        return
      }
      signInHosts.insert(host)
    }
    if action.targetFrame == nil {
      decisionHandler(.cancel)
      webView.load(action.request)
    } else {
      decisionHandler(.allow)
    }
  }
  func webView(_ w: WKWebView, didStartProvisionalNavigation nav: WKNavigation!) { error = nil }
  func webView(_ w: WKWebView, didCommit nav: WKNavigation!) {
    if MusicSite.endsSignIn(w.url) { signInHosts.removeAll() }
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
    signInHosts.removeAll()
    track = nil
    artwork("")
    busy = false
    error = "The music page stopped responding."
  }
  func schedule() {
    timer?.invalidate()
    timer = nil
    guard track?.playing == true, miniVisible, isOnMusic else { return }
    let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.refresh() }
    t.tolerance = 0.1
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }
  func refresh() {
    guard isOnMusic else { return }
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
      guard self.isOnMusic, case .success(let obj) = result else { return }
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
    imageTask = nil
    guard let url = URL(string: src), let host = MusicSite.secureHost(url),
      host.hasSuffix(".googleusercontent.com") || host.hasSuffix(".ytimg.com")
        || host.hasSuffix(".ggpht.com")
    else {
      cover = nil
      return
    }
    // Preserve the last cover while loading, and ignore stale completions
    // even for A -> B -> A skips where the URL alone is ambiguous.
    let request = UUID()
    artworkRequest = request
    imageTask = images.dataTask(with: url) { [weak self] data, response, error in
      let result: Artwork?
      if error == nil, let data, let http = response as? HTTPURLResponse,
        (200..<300).contains(http.statusCode), http.mimeType?.hasPrefix("image/") == true
      {
        result = Artwork(data: data)
      } else {
        result = nil
      }
      DispatchQueue.main.async {
        guard let self, self.artworkRequest == request, self.currentArt == src else { return }
        self.cover = result
        self.imageTask = nil
      }
    }
    imageTask?.resume()
  }
  func rate(_ expected: Track) {
    guard isOnMusic, let current = track, current.title == expected.title,
      current.artist == expected.artist,
      current.canLike, !current.ad
    else { return }
    let action = expected.liked ? "unlike" : "like"
    web.callAsyncJavaScript(
      "return globalThis.orbit?.control(action, title, artist) ?? false",
      arguments: ["action": action, "title": expected.title, "artist": expected.artist], in: nil,
      in: .defaultClient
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
    guard track != nil, isOnMusic else { return }
    let script = """
      const p = document.querySelector('#movie_player');
      if (!p?.getVolume || !p?.setVolume) return null;
      const level = Math.round(Math.min(100, Math.max(0, p.getVolume() + delta)));
      p.setVolume(level);
      if (level > 0 && delta > 0) p.unMute?.();
      return level;
      """
    web.callAsyncJavaScript(script, arguments: ["delta": amount], in: nil, in: .page) {
      [weak self] result in
      guard let self, self.isOnMusic else { return }
      if case .success(let number) = result, let percent = number as? Int {
        self.showVolume(percent)
      } else {
        // The page API is optional. The isolated bridge shares media()
        // with the playback snapshot and the transport controls.
        self.web.callAsyncJavaScript(
          "return globalThis.orbit?.volume(delta)",
          arguments: ["delta": amount], in: nil, in: .defaultClient
        ) { [weak self] result in
          if case .success(let number) = result, let percent = number as? Int {
            self?.showVolume(percent)
          }
        }
      }
    }
  }
  private func showVolume(_ percent: Int) {
    if miniVisible { message("Volume  \(percent)%", duration: 0.85) }
  }
  func control(_ name: String, _ value: Double = 0) {
    guard isOnMusic, track != nil, value.isFinite else { return }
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
