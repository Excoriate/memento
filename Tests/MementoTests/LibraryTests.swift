import AppKit
import MementoCore
import SwiftUI
import XCTest

@testable import Memento

@MainActor
final class LibraryTests: XCTestCase {
  func testCreateMoveAndRemoveFoldersWithoutLosingContents() async throws {
    let url = try temporaryFile()
    try SnippetFile(url: url).save([])
    let stale = Library(url: url)
    let library = Library(url: url)
    library.query = "old filter"
    XCTAssertFalse(library.createFolder(" / "))
    XCTAssertTrue(library.createFolder(" Work // Empty "))
    XCTAssertEqual(library.folder, "Work/Empty")
    XCTAssertEqual(library.query, "")
    XCTAssertTrue(library.items.isEmpty)
    XCTAssertEqual(Library(url: url).folders, ["Work", "Work/Empty"])
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
    XCTAssertEqual(json?["version"] as? Int, 2)
    XCTAssertFalse(stale.createFolder("Overwrite"))
    XCTAssertTrue(stale.folders.isEmpty)
    library.newSnippet()
    var draft = try XCTUnwrap(library.editing)
    XCTAssertEqual(draft.folder, "Work/Empty")
    draft.body = "keep"
    XCTAssertTrue(library.save(draft))
    XCTAssertTrue(library.createFolder("Work/Other"))
    XCTAssertTrue(library.createFolder("Workshop"))
    XCTAssertTrue(library.moveFolder("Work", to: "Archive/Work"))
    XCTAssertTrue(library.moveFolder("Archive/Work", to: ""))
    let reopened = Library(url: url)
    XCTAssertEqual(reopened.folders, ["Archive", "Empty", "Other", "Workshop"])
    draft.folder = "Empty"
    XCTAssertEqual(reopened.items, [draft])
    XCTAssertTrue(reopened.store([]))
    XCTAssertEqual(Library(url: url).folders, reopened.folders)
  }

  func testFolderAndTagIntersectionSurvivesSpellingChange() async throws {
    let library = Library(url: try temporaryFile())
    let first = Snippet(title: "First", body: "a", tags: ["Swift", "Review"], folder: "A")
    let child = Snippet(title: "Child", body: "b", tags: ["swift", "review"], folder: "A/Child")
    let sibling = Snippet(
      title: "Sibling", body: "c", tags: ["Swift", "Review"], folder: "A-Tools")
    let other = Snippet(title: "Other", body: "d", tags: ["Swift"], folder: "A")
    XCTAssertTrue(library.store([first, child, sibling, other]))
    XCTAssertEqual(library.folders, ["A", "A/Child", "A-Tools"])
    library.folder = "A"
    library.selectedTags = ["Swift", "Review"]
    XCTAssertEqual(library.results, [first, child])
    XCTAssertTrue(library.store([child, sibling, other]))
    XCTAssertEqual(library.selectedTags, ["swift", "review"])
    XCTAssertEqual(library.results, [child])
    library.newSnippet()
    XCTAssertEqual(library.editing?.folder, "A")
    XCTAssertEqual(library.editing?.tags, ["review", "swift"])
  }

  func testHighlightPreservesUnicodeAndLiteralMarkup() {
    let text = "🔧 Déboguer **raw**"
    let value = highlight(text, query: "dbgr", fuzzy: true)
    XCTAssertEqual(String(value.characters), text)
    XCTAssertEqual(value.runs.filter { $0.backgroundColor != nil }.count, 4)
    XCTAssertFalse(
      highlight(text, query: "dbgz", fuzzy: true).runs.contains { $0.backgroundColor != nil })
  }

  private func temporaryFile() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return directory.appending(path: "snippets.json")
  }

  func testEditRevealsSameIdentityAndPersistsAcrossReopen() async throws {
    let url = try temporaryFile()
    let original = Snippet(title: "Before", body: "old", tags: ["Work"], pinned: true)
    try SnippetFile(url: url).save([original])
    let library = Library(url: url)
    library.selectedTags = ["Work"]
    library.newSnippet()
    XCTAssertEqual(library.editing?.tags, ["Work"])
    library.pinnedOnly = true
    library.query = "no matches here"
    var edit = original
    edit.title = "My prompt"
    edit.body = "  new body\n"
    edit.pinned = false
    edit.tags = ["New"]
    library.editing = edit
    library.save(edit)
    XCTAssertNil(library.editing)
    let saved = try XCTUnwrap(library.current)
    XCTAssertEqual(saved.history.map(\.body), [original.body])
    XCTAssertEqual(saved.title, edit.title)
    XCTAssertEqual(saved.body, edit.body)
    XCTAssertEqual(saved.tags, edit.tags)
    XCTAssertEqual(saved.pinned, edit.pinned)
    XCTAssertEqual(library.selected, edit.id)
    XCTAssertEqual(library.items, [saved])
    let reopened = Library(url: url)
    XCTAssertEqual(reopened.items, [saved])
  }

  func testFiltersIntersectAndPinChangesPersistWithoutClearingFilters() async throws {
    let url = try temporaryFile()
    let match = Snippet(title: "Review", body: "same", tags: ["Work"])
    let otherTag = Snippet(title: "Review", body: "same", tags: ["Home"], pinned: true)
    let otherTitle = Snippet(title: "Build", body: "same", tags: ["Work"], pinned: true)
    try SnippetFile(url: url).save([otherTag, otherTitle])
    let library = Library(url: url)
    library.save(match)
    library.selectedTags = ["Work"]
    library.pinnedOnly = true
    library.query = "rvw"
    XCTAssertTrue(library.results.isEmpty)
    library.pin(match)
    var pinned = match
    pinned.pinned = true
    XCTAssertEqual(library.results, [pinned])
    XCTAssertEqual(Library(url: url).items.first { $0.id == match.id }, pinned)
    library.pin(pinned)
    XCTAssertNil(library.current)
    XCTAssertEqual(library.selectedTags, ["Work"])
    XCTAssertTrue(library.pinnedOnly)
    XCTAssertEqual(library.query, "rvw")
    XCTAssertEqual(Library(url: url).items.first { $0.id == match.id }, match)
  }

  func testRemovingLastTaggedItemClearsFilterAndEmptyLibraryStaysEmpty() async throws {
    let url = try temporaryFile()
    let item = Snippet(title: "Only", body: "prompt", tags: ["Solo"])
    try SnippetFile(url: url).save([item])
    let library = Library(url: url)
    library.selectedTags = ["Solo"]
    XCTAssertTrue(library.store([]))
    XCTAssertTrue(library.selectedTags.isEmpty)
    XCTAssertNil(library.current)
    let reopened = Library(url: url)
    XCTAssertFalse(reopened.blocked)
    XCTAssertEqual(reopened.items, [])
  }

  func testUnreadableLibraryCannotBeOverwrittenBySave() async throws {
    let url = try temporaryFile()
    let bytes = Data("damaged library".utf8)
    try bytes.write(to: url)
    let library = Library(url: url)
    XCTAssertTrue(library.blocked)
    XCTAssertNotNil(library.error)
    library.save(Snippet(title: "Replacement", body: "unsafe"))
    XCTAssertTrue(library.items.isEmpty)
    XCTAssertEqual(try Data(contentsOf: url), bytes)
  }

  func testFailedSaveKeepsDraftAndPreviouslyCommittedState() async throws {
    let url = try temporaryFile()
    let library = Library(url: url)
    let before = library.items
    XCTAssertFalse(before.isEmpty)
    let backup = url.appendingPathExtension("backup")
    try FileManager.default.moveItem(at: url, to: backup)
    // A directory at the file path fails even when tests run with write privileges.
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    let draft = Snippet(title: "Unsaved", body: "keep me")
    library.editing = draft
    library.save(draft)
    XCTAssertNotNil(library.error)
    XCTAssertEqual(library.items, before)
    XCTAssertEqual(library.editing, draft)
    try FileManager.default.removeItem(at: url)
    try FileManager.default.moveItem(at: backup, to: url)
    library.save(draft)
    XCTAssertNil(library.editing)
    XCTAssertTrue(Library(url: url).items.contains(draft))
  }

  func testCopyReplacesOldPayloadAndPreservesExactUTF8() async throws {
    let library = Library(url: try temporaryFile())
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(board.setString("stale", forType: .html))
    let item = Snippet(title: "Do not copy this", body: "  \t👋 e\u{301}\r\n$HOME **raw**  \n\n")
    XCTAssertTrue(library.copy(item, to: board))
    XCTAssertEqual(library.copied, item)
    let actual = try XCTUnwrap(board.string(forType: .string))
    XCTAssertEqual(Array(actual.utf8), Array(item.body.utf8))
    XCTAssertNil(board.string(forType: .html))
  }
}
