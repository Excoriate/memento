import MementoCore
import SwiftUI
import UniformTypeIdentifiers

struct FileActions: View {
  let library: Library
  @Environment(\.openWindow) private var openWindow
  var body: some View {
    Group {
      Button("Import Text or Code…") {
        openWindow(id: "library")
        library.importText()
      }.keyboardShortcut("o")
      Button("Export Snippet…") { if let item = library.current { library.exportText(item) } }
        .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(library.current == nil)
      Divider()
      Button("Back Up Library…") { library.exportBackup() }
      Button("Merge Library Backup…") {
        openWindow(id: "library")
        library.importBackup()
      }
    }.disabled(library.blocked || library.editing != nil)
  }
}

extension Library {
  func importText() {
    let panel = NSOpenPanel()
    panel.title = "Import snippets"
    panel.message = "Choose UTF-8 text, Markdown, or source files. Each file becomes a snippet."
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    importText(from: panel.urls)
  }

  func importText(from urls: [URL]) {
    guard !urls.isEmpty else { return }
    var additions: [Snippet] = []
    for url in urls {
      do {
        var item = try TextFile.read(url)
        item.folder = folder
        item.tags = selectedTags.sorted()
        item.pinned = pinnedOnly
        additions.append(item)
      } catch {
        self.error =
          "Import cancelled at “\(url.lastPathComponent)”. \(error.localizedDescription)"
        return
      }
    }
    if store(additions + items) {
      clearFilters()
      selected = additions.first?.id
    }
  }

  func exportText(_ item: Snippet) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = TextFile.suggestedFilename(for: item)
    panel.isExtensionHidden = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try file.checkExportDestination(url)
      try TextFile.write(item, to: url)
    } catch { self.error = error.localizedDescription }
  }

  func exportBackup() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Memento.json"
    panel.allowedContentTypes = [.json]
    panel.message = "Includes folders, snippets, notes and previous versions in plain text."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try file.export(items, to: url) } catch { self.error = error.localizedDescription }
  }

  func importBackup() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.message = "Add missing folders and snippets. If two versions differ, keep both."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let previousFolders = Set(folders)
      let count = try mergeBackup(from: url)
      let alert = NSAlert()
      alert.messageText = count == 1 ? "Added one snippet" : "Added \(count) snippets"
      let added = Set(folders).subtracting(previousFolders).count
      alert.informativeText =
        "New folders: \(added). Existing snippets were preserved. Identical versions were skipped."
      alert.runModal()
    } catch { self.error = self.error ?? error.localizedDescription }
  }

  func mergeBackup(from url: URL) throws -> Int {
    let backup = SnippetFile(url: url)
    guard let incoming = try backup.load() else {
      throw CocoaError(.fileReadNoSuchFile)
    }
    var ids = Set(items.map(\.id))
    // Compare the entire payload byte-for-byte, including history. A conflict copy
    // receives a fresh ID, so a repeat import must also recognize it by content.
    let commonID = UUID()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    func payload(_ item: Snippet) throws -> Data {
      try encoder.encode(item.identified(by: commonID))
    }
    var existing = try Set(items.map(payload))
    var additions: [Snippet] = []
    for item in incoming {
      let bytes = try payload(item)
      if ids.contains(item.id) && existing.contains(bytes) { continue }
      let addition = ids.contains(item.id) ? item.identified(by: UUID()) : item
      additions.append(addition)
      ids.insert(addition.id)
      existing.insert(bytes)
    }
    let paths = Organization.folderPaths(savedFolders + backup.folders)
    guard !additions.isEmpty || paths != savedFolders else { return 0 }
    guard store(additions + items, folders: paths) else { throw CocoaError(.fileWriteUnknown) }
    clearFilters()
    selected = additions.first?.id
    return additions.count
  }
}
