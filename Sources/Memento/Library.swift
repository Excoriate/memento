import AppKit
import MementoCore
import SwiftUI

@MainActor @Observable final class Library {
  private(set) var items: [Snippet] = []
  var selected: UUID?
  var query = ""
  var selectedTags: Set<String> = []
  var folder: String?
  var folders: [String] { Organization.folders(in: items) }
  func clearFilters() {
    query = ""
    selectedTags = []
    folder = nil
    pinnedOnly = false
  }
  var pinnedOnly = false
  var editing: Snippet?
  var deleting: Snippet?
  var error: String?
  var blocked = false
  private(set) var copied: Snippet?
  private var feedback: Task<Void, Never>?
  @ObservationIgnored lazy var directShortcuts = DirectShortcuts(library: self)
  var activeShortcut: Shortcut?
  var shortcutError: String?
  let file: SnippetFile
  init(url: URL = URL.applicationSupportDirectory.appending(path: "Memento/snippets.json")) {
    file = SnippetFile(url: url)
    do {
      items = try file.loadOrCreate(Self.examples)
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
  func store(_ next: [Snippet]) -> Bool {
    guard !blocked else { return false }
    do {
      try file.save(next)
      items = next
      directShortcuts.keepOnly(Set(next.map(\.id)))
      copied = nil
      let activeKeys = Set(selectedTags.map(Organization.tagKey))
      selectedTags = Set(tags.filter { activeKeys.contains(Organization.tagKey($0)) })
      if let folder, !folders.contains(folder) { self.folder = nil }
      return true
    } catch {
      self.error = "Couldn’t save your changes. \(error.localizedDescription)"
      return false
    }
  }
  @discardableResult func save(_ item: Snippet, reveal: Bool = true) -> Bool {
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
  func pin(_ item: Snippet) {
    var changed = item
    changed.pinned.toggle()
    save(changed, reveal: false)
  }
  func newSnippet() {
    editing = Snippet(
      title: "", body: "", tags: selectedTags.sorted(), pinned: pinnedOnly, folder: folder)
  }
  func copy(_ item: Snippet, to board: NSPasteboard = .general) -> Bool {
    feedback?.cancel()
    copied = nil
    board.clearContents()
    guard board.setString(item.body, forType: .string) else {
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
  static let examples = [
    Snippet(
      title: "Review a pull request",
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
      title: "Trace a bug",
      body:
        "Trace the failure from input to the first incorrect value. Give me two competing explanations and the cheapest experiment that distinguishes them.",
      tags: ["Debugging", "Prompts"], pinned: true, icon: .debug, folder: "Engineering"),
    Snippet(
      title: "Explain unfamiliar code",
      body:
        "Walk me through one real request. Show where data enters, where it changes shape, and where side effects happen. Link each step to the source.",
      tags: ["Prompts"], folder: "Engineering"),
    Snippet(
      title: "Find the busiest files",
      body:
        "git log --since='30 days ago' --name-only --format= | sort | uniq -c | sort -rn | head -20",
      tags: ["Terminal"], icon: .terminal, folder: "Terminal"),
    Snippet(
      title: "Write a commit message",
      body:
        "Summarize the staged diff in one imperative subject line. In the body, explain the failure that motivated the change and any trade-off a maintainer should know.",
      tags: ["Writing", "Prompts"], icon: .writing, folder: "Engineering"),
  ]
}
