import Cocoa
import CoreAudio
import SwiftUI
import WebKit

final class MiniPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

final class Orbit: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let player = Player()
  var item: NSStatusItem!
  let panel = MiniPanel(
    contentRect: NSRect(x: 0, y: 0, width: Mini.side, height: Mini.side), styleMask: [.borderless],
    backing: .buffered, defer: false)
  let browser = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1060, height: 720),
    styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
  let wave = Waveform()
  var searchShortcut: SearchShortcut?
  var scrollMonitor: Any?
  var pendingVolume = 0.0
  var flush: DispatchWorkItem?
  var showingOptions = false
  var hotkeys: Any?
  var externalClicks: Any?
  var localClicks: Any?

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    searchShortcut = SearchShortcut { [weak self] in self?.quickSearch() }
    installMenus()
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = item.button {
      wave.button = button
      wave.update(false)
      button.toolTip = "Orbit • YouTube Music"
      button.target = self
      button.action = #selector(toggle)
      button.sendAction(on: [.leftMouseDown, .rightMouseUp])
    }
    panel.title = "Orbit Mini Player"
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.animationBehavior = .none
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isMovableByWindowBackground = true
    panel.contentView = NSHostingView(rootView: Mini(player: player))
    panel.delegate = self
    browser.title = "Orbit  •  YouTube Music"
    browser.isReleasedWhenClosed = false
    browser.minSize = NSSize(width: 720, height: 480)
    browser.backgroundColor = NSColor(red: 0.05, green: 0.044, blue: 0.092, alpha: 1)
    browser.contentView = NSHostingView(rootView: Browser(player: player))
    browser.center()
    browser.setFrameAutosaveName("OrbitMusic")
    browser.delegate = self
    player.stateChanged = { [weak self] playing in self?.wave.update(playing) }
    player.themeChanged = { [weak self] in self?.appearance() }
    appearance()
    scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
      guard let self = self, self.player.track != nil else { return event }
      let onIcon = event.window === self.item.button?.window
      let onArt =
        event.window === self.panel
        && NSRect(x: 74, y: 96, width: 212, height: 212).contains(event.locationInWindow)
      guard onIcon || onArt else { return event }
      self.scroll(event)
      return nil
    }
    player.openWindow = { [weak self] in self?.large() }
    // Focus can change before a status button action is delivered. Only a
    // real outside click should dismiss an unpinned panel.
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    externalClicks = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] event in
      self?.dismissIfOutside(event)
    }
    localClicks = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
      self?.dismissIfOutside(event)
      return event
    }
    hotkeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self = self else { return event }
      let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
      if let shortcut = self.searchShortcut, shortcut.available, mods == shortcut.modifiers,
        event.charactersIgnoringModifiers?.lowercased() == shortcut.key
      {
        if !event.isARepeat { self.quickSearch() }
        return nil
      }
      if mods == .command {
        switch event.charactersIgnoringModifiers {
        case "f" where self.panel.isKeyWindow:
          self.player.searching = true
          return nil
        case "[" where self.browser.isKeyWindow:
          self.player.web.goBack()
          return nil
        case "]" where self.browser.isKeyWindow:
          self.player.web.goForward()
          return nil
        case "w":
          self.closeCurrent()
          return nil
        case "r" where self.browser.isKeyWindow:
          self.player.reload()
          return nil
        case "m":
          self.small()
          return nil
        case "b":
          self.player.browse()
          return nil
        default: break
        }
      }
      if self.panel.isKeyWindow {
        if event.keyCode == 53 {
          if self.player.searching { self.player.searching = false } else { self.hide() }
          return nil
        }
        if event.keyCode == 49 && !self.player.searching && !event.modifierFlags.contains(.option)
          && !(self.panel.firstResponder is NSTextView)
        {
          if self.player.track == nil {
            self.player.browse()
          } else {
            self.player.control("toggle")
          }
          return nil
        }
      }
      return event
    }
    show()
    #if ORBIT_TEST
      DispatchQueue.main.async { self.runToggleTests() }
    #endif
  }
  func installMenus() {
    let bar = NSMenu()
    let appMenu = NSMenu(title: "Orbit")
    bar.addItem(withTitle: "Orbit", action: nil, keyEquivalent: "").submenu = appMenu
    appMenu.addItem(
      withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    let edit = NSMenu(title: "Edit")
    bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
    for (title, sel, key) in [
      ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: title, action: Selector(sel), keyEquivalent: key)
    }
    NSApp.mainMenu = bar
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    show()
    return true
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func dismissIfOutside(_ event: NSEvent) {
    guard panel.isVisible, !player.pinned, !showingOptions else { return }
    if event.window === panel || event.window === item.button?.window { return }
    if let window = event.window, window.windowNumber == item.button?.window?.windowNumber {
      return
    }
    if let statusFrame = item.button?.window?.frame, statusFrame.contains(NSEvent.mouseLocation) {
      return
    }
    hide()
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if sender === browser { browser.orderOut(nil) } else { hide() }
    return false
  }
  @objc func closeCurrent() {
    if panel.isKeyWindow { hide() } else { browser.orderOut(nil) }
  }
  @objc func toggle() {
    if NSApp.currentEvent?.type == .rightMouseUp
      || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    {
      options()
      return
    }
    guard !showingOptions else { return }
    if player.miniVisible { hide() } else { show() }
  }
  func show() {
    let window = item.button?.window
    let screen = window?.screen ?? NSScreen.main
    let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    let anchor = window?.frame.midX ?? visible.maxX
    let x = max(
      visible.minX + 8, min(anchor - panel.frame.width / 2, visible.maxX - panel.frame.width - 8))
    panel.setFrameTopLeftPoint(NSPoint(x: x, y: visible.maxY - 7))
    player.miniVisible = true
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(nil)
  }
  func hide() {
    player.searching = false
    player.miniVisible = false
    panel.orderOut(nil)
  }
  func small() {
    browser.orderOut(nil)
    show()
  }
  func large() {
    if !player.pinned { hide() }
    NSApp.activate(ignoringOtherApps: true)
    if browser.isMiniaturized { browser.deminiaturize(nil) }
    browser.makeKeyAndOrderFront(nil)
  }
  func appearance() {
    NSApp.appearance = NSAppearance(named: player.theme.light ? .aqua : .darkAqua)
    panel.appearance = NSApp.appearance
    browser.appearance = NSApp.appearance
  }
  func scroll(_ event: NSEvent) {
    guard event.momentumPhase.isEmpty else { return }
    if event.phase == .began { pendingVolume = 0 }
    let delta = Double(event.scrollingDeltaY)
    guard abs(delta) > 0, abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) else { return }
    let step = event.hasPreciseScrollingDeltas ? delta / 4.5 : (delta > 0 ? 3.0 : -3.0)
    pendingVolume = max(-15, min(15, pendingVolume + step))
    guard flush == nil, abs(pendingVolume) >= 1 else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.flush = nil
      let change = self.pendingVolume.rounded(.towardZero)
      self.pendingVolume -= change
      if change != 0 { self.player.adjustVolume(change) }
    }
    flush = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: work)
  }
  @objc func quickSearch() {
    if !panel.isVisible || !panel.isKeyWindow { show() }
    player.searching = true
    player.focusRequest += 1
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func toggleHalo() { player.reactive.toggle() }
  @objc func rate(_ sender: NSMenuItem) {
    if let track = sender.representedObject as? Track { player.rate(track) }
  }
  @objc func palette(_ sender: NSMenuItem) {
    if let theme = Theme(rawValue: sender.title) { player.theme = theme }
  }
  @objc func setDevice(_ sender: NSMenuItem) {
    guard let device = sender.representedObject as? AudioDeviceID else { return }
    if !Outputs.choose(device) {
      let alert = NSAlert()
      alert.messageText = "Couldn’t switch audio output"
      alert.informativeText = "Check the device connection and try again."
      alert.runModal()
    }
  }
  @objc func soundSettings() { openSoundSettings() }
  func menuContents() -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    @discardableResult func add(
      _ text: String, _ selector: Selector, _ key: String = "", to parent: NSMenu? = nil
    ) -> NSMenuItem {
      let item = (parent ?? menu).addItem(withTitle: text, action: selector, keyEquivalent: key)
      item.target = self
      return item
    }
    let liked = player.track?.liked == true
    let like = add("Like Song", #selector(rate(_:)))
    like.toolTip =
      liked ? "Remove this song from your liked music" : "Add this song to your liked music"
    like.image = NSImage(
      systemSymbolName: liked ? "hand.thumbsup.fill" : "hand.thumbsup",
      accessibilityDescription: nil)
    like.isEnabled = player.track?.canLike == true && player.track?.ad == false
    like.representedObject = player.track
    menu.addItem(.separator())
    add("Reactive Toroid", #selector(toggleHalo)).state = player.reactive ? .on : .off
    let palettes = NSMenu(title: "Color Scheme")
    palettes.autoenablesItems = false
    for preset in Theme.allCases {
      let entry = add(preset.rawValue, #selector(palette(_:)), to: palettes)
      entry.state = player.theme == preset ? .on : .off
      entry.image = NSImage(size: NSSize(width: 25, height: 14), flipped: false) { _ in
        let path = NSBezierPath(
          roundedRect: NSRect(x: 0, y: 2, width: 25, height: 10), xRadius: 5, yRadius: 5)
        NSGradient(colors: preset.stops.map { NSColor($0) })?.draw(in: path, angle: 0)
        return true
      }
    }
    menu.addItem(withTitle: "Color Scheme", action: nil, keyEquivalent: "").submenu = palettes
    let outputs = NSMenu(title: "Audio Output")
    outputs.autoenablesItems = false
    let heading = NSMenuItem.sectionHeader(title: "Mac sound output")
    outputs.addItem(heading)
    let active = Outputs.current
    for (device, name) in Outputs.list() {
      let entry = add(name, #selector(setDevice(_:)), to: outputs)
      entry.representedObject = device
      entry.state = device == active ? .on : .off
    }
    outputs.addItem(.separator())
    add("Sound Settings…", #selector(soundSettings), to: outputs)
    menu.addItem(withTitle: "Audio Output", action: nil, keyEquivalent: "").submenu = outputs
    menu.addItem(.separator())
    add("Quit", #selector(quit))
    return menu
  }
  func options() {
    guard !showingOptions else { return }
    showingOptions = true
    defer { showingOptions = false }
    let menu = menuContents()
    if let button = item.button {
      menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 3), in: button)

    }
  }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Orbit()
app.delegate = delegate
app.run()
