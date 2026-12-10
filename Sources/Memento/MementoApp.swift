import Sparkle
import SwiftUI

@MainActor final class Session: NSObject, NSApplicationDelegate, ObservableObject {
  @Published var settingsTab = "general"
  let library = Library(preferences: .standard)
  lazy var sync = GitHubSync(library: library)
  private let hotKey = HotKey()
  private lazy var panel = QuickPanel()
  @Published private(set) var updates: SPUStandardUpdaterController?
  func applicationDidFinishLaunching(_ notification: Notification) {
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(reloadLibrary),
      name: Notification.Name("io.github.excoriate.Memento.libraryChanged"), object: nil,
      suspensionBehavior: .deliverImmediately)
    guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
    updates = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  }
  func checkUpdates() {
    guard let updates else {
      library.error =
        "This build uses manual updates. Download the latest matching build from GitHub Releases."
      return
    }
    updates.checkForUpdates(nil)
  }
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
  @objc private func reloadLibrary(_ notification: Notification) { library.refreshFromDisk() }
  func applicationDidBecomeActive(_ notification: Notification) { library.refreshFromDisk() }
  func toggle() {
    library.refreshFromDisk()
    panel.toggle(library)
  }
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
  @State private var directory: URL?
  private func importFolder() {
    openWindow(id: "library")
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Review Files"
    if panel.runModal() == .OK { directory = panel.url }
  }
  private func commands() {
    NSApp.activate()
    openWindow(id: "library")
    CommandPanel.show(
      library: session.library, quickCopy: session.toggle, settings: { openSettings() },
      agents: {
        session.settingsTab = "agents"
        openSettings()
      }, importFolder: importFolder, updates: session.checkUpdates)
  }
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
          library: session.library, showPalette: session.toggle, showCommands: commands,
          settings: { openSettings() })
      }.frame(minWidth: 880, minHeight: 520)
        .sheet(isPresented: Binding(get: { directory != nil }, set: { if !$0 { directory = nil } }))
      {
        if let directory { FolderImportView(library: session.library, directory: directory) }
      }
    }.defaultSize(width: 1130, height: 680)
      .commands {
        CommandGroup(after: .appInfo) { Button("Check for Updates…", action: session.checkUpdates) }
        CommandGroup(after: .toolbar) {
          Button("Command Palette…", action: commands).keyboardShortcut("k").disabled(
            session.library.editing != nil)
        }
        CommandGroup(replacing: .newItem) {
          Button("New Snippet…") {
            openWindow(id: "library")
            session.library.newSnippet()
          }.keyboardShortcut("n").disabled(
            session.library.blocked || session.library.editing != nil)
          Button("New Prompt Form…") {
            openWindow(id: "library")
            session.library.newPrompt()
          }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(
            session.library.blocked || session.library.editing != nil)
          Button("New Folder…") {
            openWindow(id: "library")
            session.library.creatingFolder = true
          }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(
            session.library.blocked || session.library.editing != nil)
          Button("Import Folder…", action: importFolder).disabled(
            session.library.blocked || session.library.editing != nil)
          Divider()
          FileActions(library: session.library)
        }
      }
    Settings {
      PreferencesView(session: session)
    }
    MenuBarExtra {
      Button(
        "Quick Copy   \(session.library.activeShortcut?.display ?? "No shortcut")",
        action: session.toggle)
      Button("Open Library") {
        NSApp.activate()
        openWindow(id: "library")
      }
      Button("Command Palette…", action: commands)
      Button("Check for Updates…", action: session.checkUpdates)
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

private struct PreferencesView: View {
  @ObservedObject var session: Session
  var body: some View {
    TabView(selection: $session.settingsTab) {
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
        Section("Updates") {
          if let updates = session.updates {
            Toggle(
              "Automatically check for updates",
              isOn: Binding(
                get: { updates.updater.automaticallyChecksForUpdates },
                set: { updates.updater.automaticallyChecksForUpdates = $0 }))
            Button("Check for Updates…", action: session.checkUpdates)
          } else {
            Text("This build uses manual updates.")
          }
        }
      }.formStyle(.grouped).tabItem { Label("General", systemImage: "gearshape") }.tag("general")
      AgentSettings().tabItem { Label("Agents", systemImage: "terminal") }.tag("agents")
      SyncSettings(sync: session.sync).tabItem {
        Label("GitHub", systemImage: "arrow.triangle.2.circlepath")
      }.tag("github")
    }.frame(width: 530, height: 520)
  }
}
