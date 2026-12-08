import AppKit
import Foundation
import MementoCore
import XCTest

@testable import Memento

@MainActor final class HistoryTests: XCTestCase {
  private func file() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: dir) }
    return dir.appending(path: "snippets.json")
  }

  func testOldFileLoadsWithoutRewriteAndMetadataEditsKeepHistory() async throws {
    let url = try file()
    let bytes = Data(
      """
      {"version":1,"snippets":[{"id":"\(UUID().uuidString)","title":"Old","body":"A","tags":[],"pinned":false}]}
      """.utf8)
    try bytes.write(to: url)
    let library = Library(url: url)
    var draft = try XCTUnwrap(library.current)
    XCTAssertTrue(draft.history.isEmpty)
    XCTAssertEqual(try Data(contentsOf: url), bytes)
    let before = Date()
    draft.body = "B"
    XCTAssertTrue(library.save(draft))
    let prior = try XCTUnwrap(library.current?.history.first)
    XCTAssertGreaterThanOrEqual(prior.replacedAt, before)
    XCTAssertLessThanOrEqual(prior.replacedAt, Date())
    draft.title = "Renamed"
    XCTAssertTrue(library.save(draft))
    library.pin(try XCTUnwrap(library.current))
    XCTAssertEqual(Library(url: url).current?.history, [prior])
  }

  func testHistoryKeepsTenDistinctPriorBodiesInRecencyOrder() async throws {
    let url = try file()
    let library = Library(url: url)
    var item = Snippet(title: "Versions", body: "0")
    for value in 0...12 {
      item.body = String(value)
      XCTAssertTrue(library.save(item))
    }
    XCTAssertEqual(library.current?.history.map(\.body), (2...11).reversed().map(String.init))
    item.body = "7"
    XCTAssertTrue(library.save(item))
    let reopened = Library(url: url)
    let saved = try XCTUnwrap(reopened.items.first { $0.id == item.id })
    XCTAssertEqual(
      saved.history.map(\.body), ["12", "11", "10", "9", "8", "6", "5", "4", "3", "2"])
  }

  func testRestorationIsReversibleByteExactAndPreservesCurrentMetadata() async throws {
    let url = try file()
    let library = Library(url: url)
    let first = "  e\u{301}\r\n🐾\t\n"
    let second = "  é\r\n🐾\t\n"
    XCTAssertEqual(first, second)
    XCTAssertNotEqual(Array(first.utf8), Array(second.utf8))
    var item = Snippet(title: "Before", body: first)
    XCTAssertTrue(library.save(item))
    item.body = second
    item.title = "After"
    item.tags = ["New"]
    item.folder = "Projects"
    item.pinned = true
    item.icon = .terminal
    item.fileExtension = "sh"
    XCTAssertTrue(library.save(item))
    let reopened = Library(url: url)
    let saved = try XCTUnwrap(reopened.items.first { $0.id == item.id })
    let revision = try XCTUnwrap(saved.history.first)
    XCTAssertEqual(Array(revision.body.utf8), Array(first.utf8))
    XCTAssertTrue(reopened.restore(revision.id, for: item.id))
    let restored = try XCTUnwrap(reopened.current)
    XCTAssertEqual(Array(restored.body.utf8), Array(first.utf8))
    XCTAssertEqual(restored.id, item.id)
    XCTAssertEqual(restored.title, item.title)
    XCTAssertEqual(restored.tags, item.tags)
    XCTAssertEqual(restored.folder, item.folder)
    XCTAssertEqual(restored.pinned, item.pinned)
    XCTAssertEqual(restored.icon, item.icon)
    XCTAssertEqual(restored.fileExtension, item.fileExtension)
    let undo = try XCTUnwrap(restored.history.first)
    XCTAssertTrue(reopened.restore(undo.id, for: item.id))
    let final = try XCTUnwrap(Library(url: url).items.first { $0.id == item.id })
    XCTAssertEqual(Array(final.body.utf8), Array(second.utf8))
    XCTAssertEqual(final.history.count, 1)
    XCTAssertEqual(Array(final.history[0].body.utf8), Array(first.utf8))
  }

  func testCopyingRemixedTextLeavesDiskAndHistoryUntouched() async throws {
    let url = try file()
    let library = Library(url: url)
    var copy = try XCTUnwrap(library.current)
    let saved = copy
    let before = try Data(contentsOf: url)
    copy.body = "For this paste only"
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(library.copy(copy, to: board))
    XCTAssertEqual(board.string(forType: .string), copy.body)
    XCTAssertEqual(library.current, saved)
    XCTAssertEqual(try Data(contentsOf: url), before)
  }

  func testStaleAndFailedRestoreLeaveCommittedHistoryIntact() async throws {
    let url = try file()
    let library = Library(url: url)
    var item = try XCTUnwrap(library.current)
    item.body += " change"
    XCTAssertTrue(library.save(item))
    let before = library.items
    let revision = try XCTUnwrap(library.current?.history.first)
    XCTAssertFalse(library.restore(UUID(), for: item.id))
    XCTAssertFalse(library.restore(revision.id, for: UUID()))
    let foreign = Data("new external contents".utf8)
    try foreign.write(to: url)
    XCTAssertFalse(library.restore(revision.id, for: item.id))
    XCTAssertEqual(library.items, before)
    XCTAssertNotNil(library.error)
    XCTAssertEqual(try Data(contentsOf: url), foreign)
  }
}
