import SwiftUI

@MainActor final class Session: NSObject, NSApplicationDelegate {
  let library = Library()
  lazy var sync = GitHubSync(library: library)
  private let hotKey = HotKey()
  private lazy var panel = QuickPanel()
  override init() {
    super.init()
    let saved =
      UserDefaults.standard.data(forKey: "shortcut").flatMap {
        try? JSONDecoder().decode(Shortcut.self, from: $0)
      } ?? .standard
    register(saved)
    Task { [sync] in
      while !Task.isCancelled {
        await sync.sync(background: true)
        do { try await Task.sleep(for: .seconds(300)) } catch { return }
      }
    }
    if !library.blocked { library.directShortcuts.restore() }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard library.editing != nil else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = "Quit with the snippet editor open?"
    alert.informativeText = "Any unsaved changes will be lost."
    alert.addButton(withTitle: "Keep editing")
    alert.addButton(withTitle: "Discard and quit")
    return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
  }
  func toggle() { panel.toggle(library) }
  func register(_ shortcut: Shortcut) {
    do {
      let data = try JSONEncoder().encode(shortcut)
      try hotKey.register(shortcut) { [weak self] in self?.toggle() }
      library.activeShortcut = shortcut
      library.shortcutError = nil
      UserDefaults.standard.set(data, forKey: "shortcut")
    } catch { library.shortcutError = error.localizedDescription }
  }
}

@main struct MementoApp: App {
  @NSApplicationDelegateAdaptor(Session.self) private var session
  @Environment(\.openWindow) private var openWindow
  @Environment(\.openSettings) private var openSettings
  var body: some Scene {
    Window("Memento", id: "library") {
      VStack(spacing: 0) {
        if let error = session.library.shortcutError {
          HStack {
            Text(error)
            SettingsLink { Text("Settings…") }
          }.padding(8)
        }
        LibraryView(
          library: session.library, showPalette: session.toggle, settings: { openSettings() })
      }.frame(minWidth: 880, minHeight: 520)
    }.defaultSize(width: 1130, height: 680)
      .commands {
        CommandGroup(replacing: .newItem) {
          Button("New Snippet…") {
            openWindow(id: "library")
            session.library.newSnippet()
          }.keyboardShortcut("n").disabled(
            session.library.blocked || session.library.editing != nil)
          Divider()
          FileActions(library: session.library)
        }
      }
    Settings {
      TabView {
        Form {
          Section {
            LabeledContent("Global shortcut") {
              ShortcutRecorder(shortcut: session.library.activeShortcut, onChange: session.register)
            }
            if let error = session.library.shortcutError { Text(error).foregroundStyle(.red) }
            Button("Restore Option–Space") { session.register(.standard) }
          } header: {
            Text("Quick Copy")
          } footer: {
            Text(
              "Open Quick Copy from any app. Use ↑ and ↓ to select, Return to copy, then ⌘V to paste."
            )
          }
          Section {
            Button("Show snippets in Finder") {
              NSWorkspace.shared.activateFileViewerSelecting([
                URL.applicationSupportDirectory.appending(path: "Memento/snippets.json")
              ])
            }
          } header: {
            Text("Library")
          } footer: {
            Text("Snippets are stored as plain text on this Mac.")
          }
        }.formStyle(.grouped).tabItem { Label("General", systemImage: "gearshape") }
        SyncSettings(sync: session.sync).tabItem {
          Label("GitHub", systemImage: "arrow.triangle.2.circlepath")
        }
      }.frame(width: 510, height: 470)
    }
    MenuBarExtra {
      Button(
        "Quick Copy   \(session.library.activeShortcut?.display ?? "No shortcut")",
        action: session.toggle)
      Button("Open Library") {
        NSApp.activate()
        openWindow(id: "library")
      }
      if session.sync.repository != nil {
        Button(session.sync.busy ? "Syncing…" : "Sync Now") {
          Task { await session.sync.sync() }
        }.disabled(session.sync.busy)
        if let message = session.sync.message { Text(message) }
      }
      SettingsLink { Text("Settings…") }
      Divider()
      Button("Quit Memento") { NSApp.terminate(nil) }.keyboardShortcut("q")
    } label: {
      Label(
        session.library.copied == nil ? "Memento" : "Copied",
        systemImage: session.library.copied == nil
          ? "rectangle.stack.fill" : "checkmark.circle.fill")
    }
  }
}
