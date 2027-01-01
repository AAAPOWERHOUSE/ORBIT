import SwiftUI
import WebKit

typealias LocalState<Value> = SwiftUI.State<Value>

let nebula = NSImage(contentsOf: Bundle.main.url(forResource: "Nebula", withExtension: "png")!)!

struct Touch: ButtonStyle {
  var round = false
  @LocalState private var over = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        RoundedRectangle(cornerRadius: round ? 40 : 10).fill(Color.primary.opacity(over ? 0.1 : 0))
      )
      .contentShape(Rectangle()).onHover { over = $0 }
      .scaleEffect(configuration.isPressed ? 0.94 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}
struct Glyph: View {
  let icon: String, label: String
  var size: CGFloat = 15
  var action: () -> Void
  init(_ icon: String, _ label: String, _ size: CGFloat = 15, _ action: @escaping () -> Void) {
    self.icon = icon
    self.label = label
    self.size = size
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: size, weight: .medium))
        .frame(width: max(30, size + 16), height: max(30, size + 16))
    }.buttonStyle(Touch(round: true)).help(label).accessibilityLabel(label)
  }
}
struct Rail: View {
  var value: Double
  var label: String
  var color: AnyShapeStyle
  var submit: (Double) -> Void
  @LocalState private var drag: Double?
  @LocalState private var over = false
  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      let fraction = min(1, max(0, drag ?? value))
      ZStack(alignment: .leading) {
        Capsule().fill(Color.primary.opacity(0.17)).frame(height: 4)
        Capsule().fill(color).frame(width: width * fraction, height: 4)
        Circle().fill(Color.primary).frame(width: 9, height: 9)
          .scaleEffect(over || drag != nil ? 1.25 : 0.78)
          .offset(x: width * fraction - 4.5)
      }.frame(height: geo.size.height).contentShape(Rectangle())
        .onHover { over = $0 }
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { drag = max(0, min(1, $0.location.x / width)) }
            .onEnded {
              submit(max(0, min(1, $0.location.x / width)))
              drag = nil
            })
    }.frame(height: 18)
      .accessibilityElement().accessibilityLabel(label).accessibilityValue(
        "\(Int(value*100)) percent"
      )
      .accessibilityAdjustableAction { dir in
        submit(max(0, min(1, value + (dir == .increment ? 0.05 : -0.05))))
      }
  }
}
struct Mini: View {
  static let side: CGFloat = 360
  static let coverSide: CGFloat = 212
  static let toroidHeight: CGFloat = 222
  @ObservedObject var player: Player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var theme: Theme { player.theme }
  private var mist: Color { theme.muted }
  private var iris: Color { theme.accent }
  private var beam: LinearGradient { theme.beam }
  private var ink: Color { theme.base }
  @ViewBuilder func nebulaArt(_ width: CGFloat, _ height: CGFloat) -> some View {
    let art = Image(nsImage: nebula).resizable().scaledToFit().frame(width: width, height: height)
    if theme == .cosmic { art } else { beam.frame(width: width, height: height).mask(art) }
  }
  @LocalState private var query = ""
  @LocalState private var overCover = false
  @FocusState private var focused: Bool
  func search() {
    let text = query
    query = ""
    player.searching = false
    player.search(text)
  }
  var header: some View {
    HStack(spacing: 5) {
      if player.searching {
        HStack(spacing: 7) {
          Glyph("magnifyingglass", "Submit search", 14) { search() }.foregroundStyle(iris)
          TextField("", text: $query, prompt: Text("Search YouTube Music").foregroundColor(mist))
            .textFieldStyle(.plain).font(.system(size: 14)).focused($focused)
            .onSubmit { search() }.accessibilityLabel("Search YouTube Music")
            .onAppear { DispatchQueue.main.async { focused = true } }
          Glyph("xmark.circle.fill", "Close search", 15) {
            player.searching = false
            query = ""
          }.foregroundStyle(mist)
        }.padding(.horizontal, 3).background(theme.text.opacity(0.09), in: Capsule())
      } else {
        Image(systemName: "waveform").font(.system(size: 19, weight: .bold)).foregroundStyle(beam)
        Text("ORBIT").font(.system(size: 13, weight: .bold, design: .rounded)).tracking(3.3)
        Spacer()
        Glyph("magnifyingglass", "Search YouTube Music", 15) { player.searching = true }
          .foregroundStyle(mist)
        Glyph(
          player.pinned ? "pin.fill" : "pin", player.pinned ? "Unpin player" : "Keep player on top",
          14
        ) {
          player.pinned.toggle()
        }.foregroundStyle(player.pinned ? iris : mist)
        Glyph("arrow.up.left.and.arrow.down.right", "Open YouTube Music", 14) { player.browse() }
          .foregroundStyle(mist)
      }
    }.frame(height: 34)
  }
  func shortcut(_ icon: String, _ title: String, _ path: String) -> some View {
    Button {
      player.browse(path)
    } label: {
      VStack(spacing: 4) {
        Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(iris)
        Text(title).font(.system(size: 12, weight: .medium))
      }.frame(maxWidth: .infinity).frame(height: 48)
    }.buttonStyle(Touch())
  }
  var welcome: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      Button {
        player.browse()
      } label: {
        ZStack {
          nebulaArt(302, 184)
          Image(systemName: "play.fill").font(.system(size: 23, weight: .bold))
            .shadow(color: iris, radius: 10).offset(x: 2, y: -2)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).help("Open YouTube Music").accessibilityLabel("Open YouTube Music")
      Button {
        player.browse()
      } label: {
        Text(
          player.error != nil
            ? "Retry connection" : player.loading ? "Opening player…" : "YouTube Music"
        )
        .font(.system(size: 23, weight: .semibold, design: .rounded))
        .padding(.horizontal, 10).frame(height: 34)
      }.buttonStyle(Touch()).help("Open YouTube Music")
      Spacer(minLength: 6)
      HStack(spacing: 4) {
        shortcut("house", "Home", "")
        shortcut("safari", "Explore", "explore")
        shortcut("music.note.list", "Library", "library")
      }
    }
  }
  func clock(_ seconds: Double) -> String {
    let v = Int(max(0, seconds))
    return v >= 3600
      ? String(format: "%d:%02d:%02d", v / 3600, v / 60 % 60, v % 60)
      : String(format: "%d:%02d", v / 60, v % 60)
  }
  func artwork(_ item: Track) -> some View {
    Button {
      player.control("toggle")
    } label: {
      ZStack {
        if let img = player.cover?.image {
          Image(nsImage: img).resizable().scaledToFill().frame(
            width: Self.coverSide, height: Self.coverSide)
        } else {
          nebulaArt(300, Self.coverSide)
        }
        if !item.playing || overCover {
          RadialGradient(
            colors: [.black.opacity(0.50), .black.opacity(0.22), .clear], center: .center,
            startRadius: 10, endRadius: 58
          )
          .frame(width: 120, height: 120)
          Image(systemName: item.playing ? "pause.fill" : "play.fill")
            .font(.system(size: 22, weight: .bold)).offset(x: item.playing ? 0 : 1.5)
            .foregroundStyle(.white).frame(width: 54, height: 54).background(
              .black.opacity(0.62), in: Circle()
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.24)))
        }
      }
      .frame(width: Self.coverSide, height: Self.coverSide)
      .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.18)))
      .contentShape(Rectangle())
      .shadow(color: .black.opacity(0.38), radius: 12, y: 6)
      .animation(.easeOut(duration: 0.14), value: overCover)
    }.background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.frame(in: .named("mini")), initial: true) { _, rect in
          // NSEvent uses a bottom-left origin. SwiftUI places zero at the top.
          player.artworkFrame = CGRect(
            x: rect.minX, y: Self.side - rect.maxY, width: rect.width, height: rect.height)
        }
      }
    }.buttonStyle(.plain).help(item.playing ? "Pause" : "Play")
      .accessibilityLabel(item.playing ? "Pause" : "Play").onHover { overCover = $0 }
  }
  func playing(_ item: Track) -> some View {
    VStack(spacing: 0) {
      Spacer(minLength: 4)
      HStack(spacing: 0) {
        Glyph("backward.end.fill", "Previous song", 20) { player.control("previous") }.disabled(
          item.ad
        ).opacity(item.ad ? 0.35 : 1)
        Spacer(minLength: 0)
        artwork(item)
        Spacer(minLength: 0)
        Glyph("forward.end.fill", "Next song", 20) { player.control("next") }.disabled(item.ad)
          .opacity(item.ad ? 0.35 : 1)
      }.background {
        if player.cover != nil {
          Toroid(
            active: player.miniVisible && item.playing && !reduceMotion,
            theme: theme
          )
          .frame(width: Self.side, height: Self.toroidHeight).allowsHitTesting(false)
        }
      }
      Spacer(minLength: 6)
      Button {
        player.openTrack(artist: false)
      } label: {
        Text(item.ad || item.title.isEmpty ? "YouTube Music" : item.title)
          .font(.system(size: 19, weight: .semibold, design: .rounded)).lineLimit(1)
          .padding(.horizontal, 7).frame(height: 25)
      }.buttonStyle(Touch()).help("Show song · " + item.title)
      Button {
        player.openTrack(artist: true)
      } label: {
        Text(
          player.notice
            ?? (item.ad ? "Advertisement" : (item.artist.isEmpty ? "YouTube Music" : item.artist))
        )
        .font(.system(size: 14, weight: .medium)).foregroundStyle(mist).lineLimit(1)
        .padding(.horizontal, 7).frame(height: 21)
      }.buttonStyle(Touch()).help("Show artist · " + item.artist)
        .disabled(item.ad || item.artist.isEmpty || player.notice != nil)
      Spacer(minLength: 3)
      HStack(spacing: 10) {
        Text(clock(item.elapsed)).fixedSize()
        Rail(
          value: item.duration > 0 ? item.elapsed / item.duration : 0, label: "Position",
          color: AnyShapeStyle(beam)
        ) {
          player.control("seek", $0 * item.duration)
        }.disabled(item.duration <= 0 || item.ad)
        Text(item.duration > 0 ? clock(item.duration) : "LIVE").fixedSize()
      }.font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(mist)
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      header
      if let item = player.track { playing(item) } else { welcome }
    }.padding(.horizontal, 17).padding(.top, 9).padding(.bottom, 13)
      .frame(width: Self.side, height: Self.side)
      .coordinateSpace(name: "mini")
      .background {
        ZStack {
          ink
          RadialGradient(
            colors: [theme.glow, ink], center: UnitPoint(x: 0.45, y: 0.25), startRadius: 5,
            endRadius: 295)
          if let img = player.cover?.backdrop {
            Image(nsImage: img).resizable().scaledToFill().frame(
              width: Self.side, height: Self.side
            ).opacity(theme == .cosmic ? 0.39 : (theme.light ? 0.15 : 0.22))
              .mask(
                LinearGradient(
                  colors: [.white, .white, .clear], startPoint: .top, endPoint: .bottom))
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(
          theme.text.opacity(0.18), lineWidth: 1)
      )
      .foregroundStyle(theme.text).environment(\.colorScheme, theme.light ? .light : .dark)
  }
}
struct Site: NSViewRepresentable {
  let web: WKWebView
  func makeNSView(context: Context) -> WKWebView { web }
  func updateNSView(_ view: WKWebView, context: Context) {}
}
struct Browser: View {
  @ObservedObject var player: Player
  private var ink: Color { player.theme.base }
  private var iris: Color { player.theme.accent }
  private var mist: Color { player.theme.muted }
  var body: some View {
    ZStack {
      Site(web: player.web)
      if let error = player.error {
        VStack(spacing: 14) {
          Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(iris)
          Text("Couldn’t load YouTube Music").font(.title2.bold())
          Text(error).foregroundStyle(mist).frame(maxWidth: 460).multilineTextAlignment(.center)
          HStack {
            Button("Try again") { player.reload() }
            Button("Music home") { player.browse("") }
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(ink)
      }
    }.background(ink).preferredColorScheme(player.theme.light ? .light : .dark)
  }
}
