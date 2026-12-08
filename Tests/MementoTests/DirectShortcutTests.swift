import AppKit
import Carbon
import MementoCore
import XCTest

@testable import Memento

@MainActor final class DirectShortcutTests: XCTestCase {
  private func fixture() throws -> (Library, UserDefaults, URL) {
    _ = NSApplication.shared
    let suite = "MementoTests.\(UUID().uuidString)"
    let url = FileManager.default.temporaryDirectory.appending(path: suite)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    addTeardownBlock {
      UserDefaults.standard.removePersistentDomain(forName: suite)
      try FileManager.default.removeItem(at: url)
    }
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let library = Library(url: url.appending(path: "snippets.json"))
    library.directShortcuts = DirectShortcuts(library: library, defaults: defaults)
    return (library, defaults, url.appending(path: "snippets.json"))
  }

  private func chord(_ code: Int) throws -> Shortcut {
    let mask = controlKey | optionKey | shiftKey | cmdKey
    let data = Data("{\"code\":\(code),\"modifiers\":\(mask),\"key\":\"F\"}".utf8)
    return try JSONDecoder().decode(Shortcut.self, from: data)
  }

  func testConflictPreservesPreviousBindingAndPreferenceUntilRemoval() async throws {
    let (library, defaults, _) = try fixture()
    let first = library.items[0].id
    let second = library.items[1].id
    let a = try chord(kVK_F16)
    let b = try chord(kVK_F17)
    let keys = library.directShortcuts
    keys.set(a, for: first)
    keys.set(b, for: second)
    defer {
      keys.set(nil, for: first)
      keys.set(nil, for: second)
    }
    XCTAssertEqual(keys.active(first), a)
    XCTAssertEqual(keys.active(second), b)
    keys.set(a, for: second)
    XCTAssertNotNil(keys.errors[second])
    XCTAssertEqual(keys.active(second), b)
    let saved = try XCTUnwrap(defaults.data(forKey: "snippetShortcut." + second.uuidString))
    XCTAssertEqual(try JSONDecoder().decode(Shortcut.self, from: saved), b)
    keys.set(nil, for: first)
    XCTAssertNil(defaults.object(forKey: "snippetShortcut." + first.uuidString))
    keys.set(a, for: second)
    XCTAssertNil(keys.errors[second])
    XCTAssertEqual(keys.active(second), a)
  }

  func testRestoreCopiesCurrentBodyEvenWhenFilteredAndDeletionReleasesKey() async throws {
    let (library, defaults, _) = try fixture()
    var item = library.items[0]
    let key = "snippetShortcut." + item.id.uuidString
    let shortcut = try chord(kVK_F18)
    defaults.set(try JSONEncoder().encode(shortcut), forKey: key)
    let keys = library.directShortcuts
    keys.restore()
    XCTAssertEqual(keys.active(item.id), shortcut)
    item.body = "  edited\n\n🪶\n"
    library.save(item)
    library.query = "no matching snippets"
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    keys.copy(item.id, to: board)
    XCTAssertEqual(board.string(forType: .string), item.body)
    XCTAssertEqual(library.copied, library.items.first { $0.id == item.id })
    XCTAssertTrue(library.store(library.items.filter { $0.id != item.id }))
    XCTAssertNil(keys.active(item.id))
    XCTAssertNil(defaults.object(forKey: key))
    board.clearContents()
    keys.copy(item.id, to: board)
    XCTAssertNil(board.string(forType: .string))
    let other = HotKey()
    try other.register(shortcut) {}
    try other.unregister()
  }

  func testUnavailableRestoredKeyCanBeClearedAndOrphansArePruned() async throws {
    let (library, defaults, _) = try fixture()
    let id = library.items[0].id
    let key = "snippetShortcut." + id.uuidString
    let orphan = "snippetShortcut." + UUID().uuidString
    let shortcut = try chord(kVK_F19)
    let blocker = HotKey()
    try blocker.register(shortcut) {}
    defer { try? blocker.unregister() }
    for name in [key, orphan] { defaults.set(try JSONEncoder().encode(shortcut), forKey: name) }
    let keys = library.directShortcuts
    keys.restore()
    XCTAssertNil(keys.active(id))
    XCTAssertEqual(keys.assigned[id], shortcut)
    XCTAssertNotNil(keys.errors[id])
    XCTAssertNil(defaults.object(forKey: orphan))
    keys.set(nil, for: id)
    XCTAssertNil(keys.errors[id])
    XCTAssertNil(defaults.object(forKey: key))
  }

  func testFailedDeletionAndUnreadableLibraryPreserveBindings() async throws {
    let (library, defaults, url) = try fixture()
    let id = library.items[0].id
    let key = "snippetShortcut." + id.uuidString
    let shortcut = try chord(kVK_F15)
    let keys = library.directShortcuts
    keys.set(shortcut, for: id)
    defer { keys.set(nil, for: id) }
    try Data("invalid library".utf8).write(to: url)
    XCTAssertFalse(library.store([]))
    XCTAssertEqual(keys.active(id), shortcut)
    let blocked = Library(url: url)
    XCTAssertTrue(blocked.blocked)
    let restored = DirectShortcuts(library: blocked, defaults: defaults)
    restored.restore()
    XCTAssertNil(restored.active(id))
    XCTAssertNotNil(defaults.object(forKey: key))
  }
}
