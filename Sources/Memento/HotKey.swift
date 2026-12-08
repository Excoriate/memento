import Carbon
import SwiftUI

struct Shortcut: Codable, Equatable, Sendable {
  fileprivate let code: UInt32
  fileprivate let modifiers: UInt32
  fileprivate let key: String

  static let standard = Shortcut(
    code: UInt32(kVK_Space), modifiers: UInt32(optionKey), key: "Space")

  var display: String {
    [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
      .filter { modifiers & UInt32($0.0) != 0 }
      .map(\.1).joined() + key
  }

  fileprivate var valid: Bool {
    // Leave Command and Shift-Command available for editing and app commands on every layout.
    let required = UInt32(controlKey | optionKey)
    return code <= 127 && modifiers & required != 0
      && modifiers & ~(required | UInt32(shiftKey | cmdKey)) == 0 && !key.isEmpty
  }

  @MainActor static func capture(_ event: NSEvent) -> Shortcut? {
    let flags = event.modifierFlags
    var mask: UInt32 = 0
    if flags.contains(.control) { mask |= UInt32(controlKey) }
    if flags.contains(.option) { mask |= UInt32(optionKey) }
    if flags.contains(.shift) { mask |= UInt32(shiftKey) }
    if flags.contains(.command) { mask |= UInt32(cmdKey) }

    let special = [
      kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥",
      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]
    guard
      let key = special[Int(event.keyCode)]
        ?? event.characters(byApplyingModifiers: [])?.uppercased(),
      key.unicodeScalars.allSatisfy({
        !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700
      })
    else { return nil }
    let result = Shortcut(code: UInt32(event.keyCode), modifiers: mask, key: key)
    return result.valid ? result : nil
  }
}

private struct RegistrationError: LocalizedError {
  let status: OSStatus

  var errorDescription: String? {
    switch status {
    case OSStatus(eventHotKeyExistsErr):
      "That shortcut is already in use. Try a different combination."
    case OSStatus(paramErr): "Choose a shortcut with Control or Option."
    default: "macOS couldn’t set the shortcut (error \(status)). Try a different combination."
    }
  }
}

@MainActor
final class HotKey {
  // One application handler routes only live registration IDs. Queued events
  // for a previous shortcut cannot invoke its replacement.
  private static let signature: OSType = 0x4D65_6D6F  // Memo
  private static var installed = false
  private static var nextID: UInt32 = 0
  private static var bindings:
    [UInt32: (ref: EventHotKeyRef, shortcut: Shortcut, action: @MainActor () -> Void)] = [:]
  private var current: (id: UInt32, shortcut: Shortcut)?

  func register(_ shortcut: Shortcut, action: @escaping @MainActor () -> Void) throws {
    guard shortcut.valid else { throw RegistrationError(status: OSStatus(paramErr)) }
    if let current, current.shortcut.code == shortcut.code,
      current.shortcut.modifiers == shortcut.modifiers
    {
      Self.bindings[current.id]?.action = action
      return
    }
    try Self.installHandler()
    Self.nextID &+= 1
    let id = Self.nextID
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      shortcut.code, shortcut.modifiers, EventHotKeyID(signature: Self.signature, id: id),
      GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref
    )
    guard status == noErr, let ref else { throw RegistrationError(status: status) }

    do {
      try unregister()
    } catch {
      Self.release(ref)
      throw error
    }
    Self.bindings[id] = (ref, shortcut, action)
    current = (id, shortcut)
  }

  func unregister() throws {
    guard let current, let binding = Self.bindings[current.id] else { return }
    let status = UnregisterEventHotKey(binding.ref)
    guard status == noErr else { throw RegistrationError(status: status) }
    Self.bindings.removeValue(forKey: current.id)
    self.current = nil
  }

  private static func installHandler() throws {
    guard !installed else { return }
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var id = EventHotKeyID()
        let status = GetEventParameter(
          event, EventParamName(kEventParamDirectObject),
          EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        guard status == noErr else { return status }
        return MainActor.assumeIsolated {
          guard id.signature == HotKey.signature, let binding = HotKey.bindings[id.id]
          else { return OSStatus(eventNotHandledErr) }
          // Carbon consumes an already registered chord before the local recorder sees it.
          if let recorder = KeyCapture.recording, recorder.window?.isVisible == true {
            recorder.receiveShortcut?(binding.shortcut)
          } else {
            binding.action()
          }
          return noErr
        }
      }, 1, &type, nil, nil)
    guard status == noErr else { throw RegistrationError(status: status) }
    installed = true
  }

  private static func release(_ ref: EventHotKeyRef) {
    let status = UnregisterEventHotKey(ref)
    if status != noErr { NSLog("Memento could not release a shortcut (%d)", status) }
  }

  deinit {
    guard let id = current?.id else { return }
    DispatchQueue.main.async {
      if let binding = HotKey.bindings.removeValue(forKey: id) { HotKey.release(binding.ref) }
    }
  }
}

struct ShortcutRecorder: View {
  let shortcut: Shortcut?
  let onChange: (Shortcut) -> Void
  @State private var recording = false
  @State private var invalid = false

  var body: some View {
    Button {
      invalid = false
      recording = true
    } label: {
      Label(shortcut?.display ?? "Set shortcut…", systemImage: "keyboard")
        .font(.system(.body, design: .rounded, weight: .medium))
        .padding(.horizontal, 4)
        .contentTransition(.numericText())
    }
    .animation(.easeOut(duration: 0.15), value: shortcut)
    .accessibilityLabel("Change global shortcut")
    .accessibilityValue(shortcut?.display ?? "No active shortcut")
    .help("Record a new keyboard shortcut")
    .popover(isPresented: $recording) {
      VStack(spacing: 10) {
        Image(systemName: "keyboard.badge.ellipsis")
          .font(.title).foregroundStyle(Color.accentColor)
        Text("Press your shortcut").font(.headline)
        Text(
          invalid
            ? "Try a letter or Space with ⌃ or ⌥." : "Include Control or Option."
        )
        .foregroundStyle(invalid ? Color.orange : .secondary)
        Button("Cancel") { recording = false }
          .keyboardShortcut(.cancelAction)
      }
      .padding(20)
      .background(
        KeyCapture(receiveShortcut: { value in
          recording = false
          onChange(value)
        }) { event in
          if event.keyCode == kVK_Escape {
            recording = false
          } else if let value = Shortcut.capture(event) {
            recording = false
            onChange(value)
          } else {
            invalid = true
            NSSound.beep()
          }
        })
    }
  }
}

// Capture command equivalents before the menu handles them, only in this popover.
private struct KeyCapture: NSViewRepresentable {
  static weak var recording: CaptureView?
  let receiveShortcut: (Shortcut) -> Void
  let receive: (NSEvent) -> Void

  final class CaptureView: NSView {
    var monitor: Any?
    var receiveShortcut: ((Shortcut) -> Void)?
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      window?.makeKey()
      window?.makeFirstResponder(self)
    }
  }

  func makeNSView(context: Context) -> CaptureView {
    let view = CaptureView()
    view.receiveShortcut = receiveShortcut
    Self.recording = view
    view.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view] event in
      guard let window = view?.window, event.window === window else { return event }
      if !event.isARepeat { receive(event) }
      return nil
    }
    return view
  }

  func updateNSView(_ view: CaptureView, context: Context) {}

  static func dismantleNSView(_ view: CaptureView, coordinator: ()) {
    if recording === view { recording = nil }
    if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
  }
}
