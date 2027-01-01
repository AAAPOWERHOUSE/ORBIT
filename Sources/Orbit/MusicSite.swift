import Foundation

enum MusicSite {
  static let home = URL(string: "https://music.youtube.com/")!
  static let host = home.host!
  private static let musicHosts: Set<String> = [
    host, "www.youtube.com", "youtube.com", "consent.youtube.com",
  ]
  private static let accountHosts: Set<String> = [
    "accounts.google.com", "accounts.youtube.com", "consent.google.com", "gds.google.com",
  ]

  static func secureHost(_ url: URL?) -> String? {
    guard let url, url.scheme?.lowercased() == "https", url.port == nil || url.port == 443,
      url.user == nil, url.password == nil, let host = url.host?.lowercased(), !host.isEmpty
    else { return nil }
    return host
  }

  enum Destination: Equatable {
    case trusted
    case confirm(String)
    case external
    case blocked
  }

  // An additional sign-in host is trusted only after a user decision and
  // only for the current flow. Never trust a domain merely containing "google".
  static func destination(_ url: URL, from origin: URL?, approved: Set<String>, link: Bool)
    -> Destination
  {
    guard let host = secureHost(url) else { return .blocked }
    if musicHosts.contains(host) || accountHosts.contains(host) || approved.contains(host) {
      return .trusted
    }
    if let source = secureHost(origin) {
      if accountHosts.contains(source) || approved.contains(source) { return .confirm(host) }
      if musicHosts.contains(source)
        && host.range(
          of: #"^(accounts|consent)\.google\.((com|co)\.)?[a-z]{2}$"#, options: .regularExpression)
          != nil
      {
        return .confirm(host)
      }
    }
    return link ? .external : .blocked
  }

  static func endsSignIn(_ url: URL?) -> Bool {
    guard let host = secureHost(url) else { return true }
    return musicHosts.contains(host)
  }

  static func searchURL(_ text: String) -> URL {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if query.isEmpty { return home }
    if let link = URLComponents(string: query), let url = link.url,
      secureHost(url) == host, link.port == nil, link.path == "/watch",
      link.queryItems?.contains(where: { $0.name == "v" && $0.value?.isEmpty == false }) == true
    {
      return url
    }
    var parts = URLComponents(
      url: home.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
    parts.queryItems = [URLQueryItem(name: "q", value: query)]
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    return parts.url!
  }
}
