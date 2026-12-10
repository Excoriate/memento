import AppKit
import MementoCore
import SwiftUI

@MainActor @Observable final class Library {
  private(set) var items: [Snippet] = [] {
    didSet { formIDs = Set(items.lazy.filter { PromptForm(snippet: $0) != nil }.map(\.id)) }
  }
  // Search and command rows redraw on every keystroke. Classify only when the library changes.
  private(set) var formIDs: Set<UUID> = []
  var selected: UUID?
  var query = ""
  var selectedTags: Set<String> = []
  var folder: String?
  var creatingFolder = false
  private let preferences: UserDefaults?
  private(set) var colors: [String: LibraryColor] = [:] {
    didSet { preferences?.set(colors.mapValues(\.rawValue), forKey: "folderColors") }
  }
  func setColor(_ color: LibraryColor?, for folder: String) {
    colors[folder] = color
  }
  func folderColor(_ path: String) -> Color { (colors[path] ?? .orange).color }
  private(set) var savedFolders: [String] = []
  var folders: [String] { Organization.folders(in: items, including: savedFolders) }

  @discardableResult func createFolder(_ name: String) -> Bool {
    guard let path = Organization.folder(name), store(items, folders: savedFolders + [path]) else {
      return false
    }
    clearFilters()
    folder = path
    return true
  }

  func moveFolder(_ source: String, to destination: String) -> Bool {
    let paths = savedFolders.compactMap {
      Organization.movedFolder($0, from: source, to: destination)
    }
    let moved = Organization.moveFolder(source, to: destination, in: items)
    guard store(moved, folders: paths) else { return false }
    clearFilters()
    colors = LibraryColor.moving(colors, from: source, to: destination)
    folder = Organization.folder(destination)
    return true
  }

  func clearFilters() {
    query = ""
    selectedTags = []
    folder = nil
    pinnedOnly = false
  }
  var pinnedOnly = false
  // The editor owns its draft. Remember the saved version it started from even as
  // notifications advance the library's disk baseline underneath the open sheet.
  private var original: Snippet?
  var editing: Snippet? {
    didSet {
      if editing?.id != oldValue?.id {
        original = items.first { $0.id == editing?.id }
        draftConflict = false
      }
    }
  }

  static func identical(_ lhs: Snippet?, _ rhs: Snippet?) -> Bool {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    do { return try encoder.encode(lhs) == encoder.encode(rhs) } catch { return false }
  }

  private(set) var draftConflict = false
  var deleting: Snippet?
  var error: String?
  var blocked = false
  private(set) var copied: Snippet?
  private var feedback: Task<Void, Never>?
  @ObservationIgnored lazy var directShortcuts = DirectShortcuts(library: self)
  var activeShortcut: Shortcut?
  var shortcutError: String?
  let file: SnippetFile
  init(
    url: URL = URL.applicationSupportDirectory.appending(path: "Memento/snippets.json"),
    preferences: UserDefaults? = nil
  ) {
    self.preferences = preferences
    colors = (preferences?.dictionary(forKey: "folderColors") as? [String: String] ?? [:])
      .compactMapValues(LibraryColor.init(rawValue:))
    file = SnippetFile(url: url)
    do {
      items = try file.loadOrCreate(Self.examples)
      savedFolders = file.folders
      selected = results.first?.id
    } catch {
      blocked = true
      self.error =
        "Couldn’t open \(url.path). Your library is protected from edits. Check the file and reopen Memento.\n\n\(error.localizedDescription)"
    }
  }
  var tags: [String] {
    Organization.uniqueTags(items.flatMap(\.tags)).sorted {
      $0.localizedStandardCompare($1) == .orderedAscending
    }
  }
  var results: [Snippet] {
    Search.results(
      items.filter { item in
        (!pinnedOnly || item.pinned)
          && (folder.map { Organization.contains(item, in: $0) } ?? true)
          && selectedTags.allSatisfy { tag in
            item.tags.contains { Organization.tagKey($0) == Organization.tagKey(tag) }
          }
      }, query: query)
  }
  var current: Snippet? {
    let rows = results
    return rows.first { $0.id == selected } ?? rows.first
  }
  private func adopt(_ next: [Snippet]) {
    savedFolders = file.folders
    items = next
    if let editing {
      draftConflict = !Self.identical(original, next.first { $0.id == editing.id })
    }
    directShortcuts.keepOnly(Set(next.map(\.id)))
    copied = nil
    let activeKeys = Set(selectedTags.map(Organization.tagKey))
    selectedTags = Set(tags.filter { activeKeys.contains(Organization.tagKey($0)) })
    if let folder, !folders.contains(folder) { self.folder = nil }
  }

  @discardableResult func refreshFromDisk() -> Bool {
    guard !blocked else { return false }
    do {
      if let next = try file.reloadIfChanged() { adopt(next) }
      return true
    } catch {
      self.error = "Couldn’t refresh the library. \(error.localizedDescription)"
      return false
    }
  }

  func deleteIfUnchanged(_ target: Snippet) {
    guard Self.identical(target, items.first(where: { $0.id == target.id })) else {
      error = "This snippet changed or was removed. Review it before deleting."
      return
    }
    _ = store(items.filter { $0.id != target.id })
  }

  func store(_ next: [Snippet], folders paths: [String]? = nil) -> Bool {
    guard !blocked else { return false }
    do {
      try file.save(next, folders: paths)
      adopt(next)
      return true
    } catch {
      self.error = "Couldn’t save your changes. \(error.localizedDescription)"
      return false
    }
  }
  @discardableResult func save(_ item: Snippet, reveal: Bool = true) -> Bool {
    if editing?.id == item.id {
      guard refreshFromDisk() else { return false }
      guard !draftConflict else {
        error = "This snippet changed or was removed elsewhere. Save your draft as a copy."
        return false
      }
    }
    var next = items
    if let i = next.firstIndex(where: { $0.id == item.id }) {
      next[i] = item
      next[i].recordEdit(from: items[i])
    } else {
      next.insert(item, at: 0)
    }
    guard store(next) else { return false }
    if reveal {
      clearFilters()
      selected = item.id
      editing = nil
    }
    return true
  }
  @discardableResult func saveDraftCopy(_ draft: Snippet) -> Bool {
    var copy = draft
    if let original { copy.recordEdit(from: original) }
    return save(copy.identified(by: UUID()))
  }
  func pin(_ item: Snippet) {
    guard Self.identical(item, items.first(where: { $0.id == item.id })) else {
      error = "This snippet changed or was removed. Review it before changing its pin."
      return
    }
    var changed = item
    changed.pinned.toggle()
    save(changed, reveal: false)
  }
  // A context menu can outlive the row snapshot that opened it.
  func edit(id: UUID) {
    guard refreshFromDisk(), let current = items.first(where: { $0.id == id }) else { return }
    editing = current
  }
  func newSnippet() {
    editing = Snippet(
      title: "", body: "", tags: selectedTags.sorted(), pinned: pinnedOnly, folder: folder)
  }
  func copy(_ item: Snippet, text: String? = nil, to board: NSPasteboard = .general) -> Bool {
    feedback?.cancel()
    copied = nil
    board.clearContents()
    guard board.setString(text ?? item.body, forType: .string) else {
      error = "Couldn’t write to the clipboard. Try copying again."
      return false
    }
    copied = item
    feedback = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
      self?.copied = nil
    }
    return true
  }
  // Stable IDs let two new libraries recognize the same examples during their first sync.
  static let examples = [
    Snippet(
      id: UUID(uuidString: "359e8797-fd12-43b0-80da-21d11555f4ab")!, title: "Review a pull request",
      body: """
        Review this diff as a maintainer. Start with the change most likely to break a caller.

        For each finding, include:
        • The file and line
        • A concrete input that triggers the problem
        • The smallest fix and a regression test

        Skip style preferences. If you find no defects, say which paths still need testing.
        """, tags: ["Review", "Prompts"], pinned: true, icon: .review, folder: "Engineering/Reviews"
    ),
    Snippet(
      id: UUID(uuidString: "e14a4112-b134-4418-9b07-1f7f390cce67")!, title: "Trace a bug",
      body:
        "Trace the failure from input to the first incorrect value. Give me two competing explanations and the cheapest experiment that distinguishes them.",
      tags: ["Debugging", "Prompts"], pinned: true, icon: .debug, folder: "Engineering"),
    Snippet(
      id: UUID(uuidString: "42f61ca8-ce44-44e7-a49f-992af17be1d2")!,
      title: "Explain unfamiliar code",
      body:
        "Walk me through one real request. Show where data enters, where it changes shape, and where side effects happen. Link each step to the source.",
      tags: ["Prompts"], folder: "Engineering"),
    Snippet(
      id: UUID(uuidString: "40a2a64a-6284-4020-9ac9-3f341d826150")!,
      title: "Find the busiest files",
      body:
        "git log --since='30 days ago' --name-only --format= | sort | uniq -c | sort -rn | head -20",
      tags: ["Terminal"], icon: .terminal, folder: "Terminal"),
    Snippet(
      id: UUID(uuidString: "04a3eb8c-9f5d-46ee-b754-5d82f094d41b")!,
      title: "Write a commit message",
      body:
        "Summarize the staged diff in one imperative subject line. In the body, explain the failure that motivated the change and any trade-off a maintainer should know.",
      tags: ["Writing", "Prompts"], icon: .writing, folder: "Engineering"),
    Snippet(
      id: UUID(uuidString: "ed4a4301-db66-4432-824d-3bf16a057417")!, title: "groupBy",
      body: """
        // Keep the original order within each group.
        export function groupBy(items, keyOf) {
          const groups = new Map()
          for (const item of items) {
            const key = keyOf(item)
            if (!groups.has(key)) groups.set(key, [])
            groups.get(key).push(item)
          }
          return groups
        }
        """, tags: ["JavaScript", "Collections"], icon: .code, folder: "Engineering/Code",
      fileExtension: "js",
      note:
        "Useful for grouping pull requests by author. Pass pr => pr.author as the second argument."),
    Snippet(
      id: UUID(uuidString: "69a7d50c-f2d8-4aae-ae9e-f0454182b6ce")!, title: "Release flow",
      body: """
        flowchart LR
          A[Commit] --> B{Tests pass?}
          B -->|Yes| C[Publish]
          B -->|No| D[Fix]
          D --> A
        """, tags: ["Mermaid", "Release"], icon: .idea, folder: "Engineering",
      fileExtension: "mmd"),
    Snippet(
      id: UUID(uuidString: "a7ea1fb0-f780-488a-8f71-2386093ac3bb")!, title: "Project labels",
      body: """
        locals {
          labels = {
            project     = var.project
            environment = terraform.workspace
            managed_by  = "terraform"
          }
        }
        """, tags: ["Terraform", "Infrastructure"], icon: .code, folder: "Engineering/Code",
      fileExtension: "tf"),
    Snippet(
      id: UUID(uuidString: "eb4e9a93-d687-4b7a-9185-95f626f5e3bd")!, title: "Release checklist",
      body: """
        # Release {{?version}}

        - [ ] Review changes since the last tag
        - [ ] Run the test suite
        - [ ] Install the published build on a clean machine

        **Rollback** · Record the last working version.
        """, tags: ["Markdown", "Release"], icon: .docs, folder: "Engineering",
      fileExtension: "md", note: "Press Tab in Quick Copy to fill in the version for this release."),
  ]
}
