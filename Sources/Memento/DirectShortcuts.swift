import SwiftUI

@MainActor @Observable final class DirectShortcuts {
  private weak var library: Library?
  private let defaults: UserDefaults
  private static let prefix = "snippetShortcut."
  private var registrations: [UUID: HotKey] = [:]
  private(set) var assigned: [UUID: Shortcut] = [:]
  private(set) var errors: [UUID: String] = [:]

  init(library: Library, defaults: UserDefaults = .standard) {
    self.library = library
    self.defaults = defaults
  }

  func restore() {
    guard let library, !library.blocked else { return }
    let ids = Set(library.items.map(\.id))
    for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(Self.prefix) {
      guard let id = UUID(uuidString: String(key.dropFirst(Self.prefix.count))) else { continue }
      guard ids.contains(id) else {
        defaults.removeObject(forKey: key)
        continue
      }
      do {
        let shortcut = try JSONDecoder().decode(Shortcut.self, from: value as? Data ?? Data())
        assigned[id] = shortcut
        try bind(shortcut, to: id)
      } catch {
        errors[id] = "Shortcut unavailable. \(error.localizedDescription)"
      }
    }
  }

  func active(_ id: UUID) -> Shortcut? {
    registrations[id] == nil ? nil : assigned[id]
  }

  func set(_ shortcut: Shortcut?, for id: UUID) {
    do {
      let key = Self.prefix + id.uuidString
      if let shortcut {
        guard library?.items.contains(where: { $0.id == id }) == true else { return }
        let data = try JSONEncoder().encode(shortcut)
        try bind(shortcut, to: id)
        defaults.set(data, forKey: key)
      } else {
        try registrations[id]?.unregister()
        registrations[id] = nil
        defaults.removeObject(forKey: key)
      }
      assigned[id] = shortcut
      errors[id] = nil
    } catch {
      errors[id] = error.localizedDescription
    }
  }

  private func bind(_ shortcut: Shortcut, to id: UUID) throws {
    let registration = registrations[id] ?? HotKey()
    try registration.register(shortcut) { [weak self] in self?.copy(id) }
    registrations[id] = registration
  }

  func copy(_ id: UUID, to board: NSPasteboard = .general) {
    guard registrations[id] != nil, let library,
      let item = library.items.first(where: { $0.id == id })
    else { return }
    if !library.copy(item, to: board) { NSSound.beep() }
  }

  func keepOnly(_ ids: Set<UUID>) {
    for id in Set(assigned.keys).union(errors.keys).subtracting(ids) {
      set(nil, for: id)
    }
  }
}

struct DirectShortcutButton: View {
  let shortcuts: DirectShortcuts
  let id: UUID
  @State private var showing = false

  var body: some View {
    let active = shortcuts.active(id)
    let error = shortcuts.errors[id]
    Button {
      showing.toggle()
    } label: {
      Label(
        active?.display ?? "Snippet shortcut",
        systemImage: error != nil
          ? "exclamationmark.triangle" : active == nil ? "keyboard" : "keyboard.fill")
    }
    .help(
      active.map { "Copy this snippet from any app with \($0.display)" }
        ?? "Set a shortcut for this snippet"
    )
    .accessibilityLabel("Snippet shortcut")
    .accessibilityValue(active?.display ?? "None active")
    .popover(isPresented: $showing) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Copy this snippet").font(.headline)
        Text("Press the shortcut in any app, then paste with ⌘V.").foregroundStyle(.secondary)
        HStack {
          ShortcutRecorder(shortcut: active) { shortcuts.set($0, for: id) }
          Spacer()
          if shortcuts.assigned[id] != nil || error != nil {
            Button("Remove") { shortcuts.set(nil, for: id) }
          }
        }
        if let error {
          if active == nil, let saved = shortcuts.assigned[id] {
            Text("Saved shortcut \(saved.display) is inactive.").font(.callout)
          }
          Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
      }.padding(16).frame(width: 300)
    }
  }
}
