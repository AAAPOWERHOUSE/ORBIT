import AppKit
import Carbon.HIToolbox
import CoreAudio

// One registered chord, with no keyboard monitoring or Accessibility permission.
final class SearchShortcut {
  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private(set) var key = " "
  private(set) var modifiers: NSEvent.ModifierFlags = .option
  var available: Bool { hotKey != nil }
  let run: () -> Void
  init(_ action: @escaping () -> Void) {
    run = action
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let result = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let context = context, let event = event else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
          id.signature == 0x4F52_4254 && id.id == 1
        else { return OSStatus(eventNotHandledErr) }
        let shortcut = Unmanaged<SearchShortcut>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { shortcut.run() }
        return noErr
      }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    guard result == noErr else { return }
    let id = EventHotKeyID(signature: 0x4F52_4254, id: 1)
    if RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &hotKey) != noErr
    {
      key = "m"
      modifiers = [.command, .shift]
      if RegisterEventHotKey(
        UInt32(kVK_ANSI_M), UInt32(cmdKey | shiftKey), id, GetApplicationEventTarget(), 0, &hotKey)
        != noErr
      {
        hotKey = nil
      }
    }
  }
  deinit {
    if let ref = hotKey { UnregisterEventHotKey(ref) }
    if let ref = handler { RemoveEventHandler(ref) }
  }
}

enum Outputs {
  static let system = AudioObjectID(kAudioObjectSystemObject)
  static func addr(_ selector: AudioObjectPropertySelector, output: Bool = false)
    -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
  }
  static var current: AudioDeviceID {
    var a = addr(kAudioHardwarePropertyDefaultOutputDevice)
    var value = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &value) == noErr else { return 0 }
    return value
  }
  static func name(_ device: AudioDeviceID) -> String? {
    var a = addr(kAudioObjectPropertyName)
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var result: Unmanaged<CFString>?
    guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &result) == noErr,
      let text = result?.takeRetainedValue()
    else { return nil }
    return text as String
  }
  static func list() -> [(AudioDeviceID, String)] {
    var a = addr(kAudioHardwarePropertyDevices)
    var bytes: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &bytes) == noErr, bytes > 0 else {
      return []
    }
    var devices = [AudioDeviceID](
      repeating: 0, count: Int(bytes) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &a, 0, nil, &bytes, &devices) == noErr else {
      return []
    }
    return devices.compactMap { id in
      var output = addr(kAudioDevicePropertyDeviceCanBeDefaultDevice, output: true)
      var valid: UInt32 = 0
      var size: UInt32 = 4
      guard AudioObjectGetPropertyData(id, &output, 0, nil, &size, &valid) == noErr, valid != 0,
        let title = name(id)
      else { return nil }
      return (id, title)
    }
  }
  static func choose(_ id: AudioDeviceID) -> Bool {
    var a = addr(kAudioHardwarePropertyDefaultOutputDevice)
    var value = id
    guard list().contains(where: { $0.0 == id }) else { return false }
    return AudioObjectSetPropertyData(
      system, &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &value) == noErr
  }
}

// Pre-rendered template frames stay readable against any menu bar wallpaper.
final class Waveform {
  weak var button: NSStatusBarButton?
  private var timer: Timer?
  private var index = 0
  var running: Bool { timer != nil }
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

func openSoundSettings() {
  NSWorkspace.shared.open(
    URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
}
