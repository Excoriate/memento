import AppKit
import Foundation
import MementoCore
import XCTest

@testable import Memento

@MainActor
final class BackupTests: XCTestCase {
  private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return directory
  }

  func testFolderOnlyBackupMergesWithLocalPathsAndRejectsFutureRemoteFields() async throws {
    let dir = try temporaryDirectory()
    let source = SnippetFile(url: dir.appending(path: "source"))
    try source.save([], folders: ["Work/New"])
    let backup = dir.appending(path: "backup")
    try source.export([], to: backup)
    let destination = dir.appending(path: "destination")
    try SnippetFile(url: destination).save([], folders: ["Local"])
    let library = Library(url: destination)
    XCTAssertEqual(try library.mergeBackup(from: backup), 0)
    XCTAssertEqual(try library.mergeBackup(from: backup), 0)
    XCTAssertEqual(Library(url: destination).folders, ["Local", "Work", "Work/New"])
    let future = Data(#"{"version":2,"snippets":[],"folders":["Work"],"extra":1}"#.utf8)
    XCTAssertThrowsError(try GitHubSync.readLibrary(future))
  }

  func testNotesAreSearchableAndBackedUpButStayOutOfClipboardAndFiles() async throws {
    let dir = try temporaryDirectory()
    let live = dir.appending(path: "live.json")
    let backup = dir.appending(path: "backup.json")
    let exported = dir.appending(path: "demo.js")
    let item = Snippet(
      title: "demo", body: "const n = 1;\r\n", fileExtension: "js", note: "Café migration")
    try SnippetFile(url: live).save([item])
    let library = Library(url: live)
    library.query = "demo.js cafe"
    XCTAssertEqual(library.results, [item])
    library.query = "demo.js missing"
    XCTAssertTrue(library.results.isEmpty)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(library.copy(item, to: board))
    XCTAssertEqual(board.string(forType: .string), item.body)
    try TextFile.write(item, to: exported)
    XCTAssertEqual(try Data(contentsOf: exported), Data(item.body.utf8))
    try library.file.export(library.items, to: backup)
    var changed = item
    changed.note = "Another project"
    XCTAssertTrue(library.save(changed))
    XCTAssertTrue(try XCTUnwrap(library.current).history.isEmpty)
    XCTAssertEqual(try library.mergeBackup(from: backup), 1)
    XCTAssertEqual(try library.mergeBackup(from: backup), 0)
    XCTAssertEqual(
      Set(Library(url: live).items.compactMap(\.note)), ["Café migration", "Another project"])
  }

  func testSyncRejectsUnknownRemoteFieldsBeforeRewriting() async throws {
    let bytes = Data(#"{"version":1,"snippets":[],"futureData":"keep me"}"#.utf8)
    XCTAssertThrowsError(try GitHubSync.readLibrary(bytes))
    XCTAssertEqual(
      try GitHubSync.readLibrary(SnippetFile.encode(Library.examples)).items, Library.examples)
  }

  func testMixedImportNamesBadFileAndCommitsOnlyAfterAllFilesDecode() async throws {
    let dir = try temporaryDirectory()
    let live = dir.appending(path: "live.json")
    let good = dir.appending(path: "review.md")
    let bad = dir.appending(path: "broken.py")
    try SnippetFile(url: live).save([])
    let library = Library(url: live)
    try Data("# Review".utf8).write(to: good)
    try Data([0]).write(to: bad)
    library.importText(from: [good, bad])
    XCTAssertTrue(library.error?.contains("broken.py") == true)
    XCTAssertTrue(library.items.isEmpty)
    XCTAssertEqual(try SnippetFile(url: live).load(), [])
    try Data("pass".utf8).write(to: bad)
    library.importText(from: [good, bad])
    XCTAssertEqual(Library(url: live).items.map(\.displayTitle), ["review.md", "broken.py"])
  }

  func testExportRoundTripsAllFieldsWithoutChangingLiveBaseline() async throws {
    let directory = try temporaryDirectory()
    let live = directory.appending(path: "live.json")
    let backup = directory.appending(path: "backup.json")
    var item = Snippet(
      title: "Build", body: "\tprint(\"e\u{301}\")\r\n  ", tags: ["Dev", "Swift"],
      pinned: true, icon: .code, folder: "Work/Tools", fileExtension: "swift")
    var previous = item
    previous.body = "older body"
    item.recordEdit(from: previous)
    XCTAssertEqual(item.history.count, 1)
    let file = SnippetFile(url: live)
    try file.save([item])
    try file.export([item], to: backup)
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: backup)) as? [String: Any])
    XCTAssertEqual(Set(object.keys), ["version", "snippets"])
    let restored = try XCTUnwrap(SnippetFile(url: backup).load())
    XCTAssertEqual(restored, [item])
    XCTAssertEqual(Array(try XCTUnwrap(restored.first).body.utf8), Array(item.body.utf8))
    // A different export must not become the live session's next write baseline.
    try file.export([], to: directory.appending(path: "empty.json"))
    try file.save([])
    XCTAssertEqual(try SnippetFile(url: backup).load(), [item])
  }

  func testExportRejectsLiveAndLockEvenThroughDirectoryAlias() async throws {
    let directory = try temporaryDirectory()
    let live = directory.appending(path: "live.json")
    let file = SnippetFile(url: live)
    try file.save([Snippet(title: "Keep", body: "original")])
    let alias = directory.appending(path: "alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: directory)
    for target in [live, live.appendingPathExtension("lock")] {
      let before = try Data(contentsOf: target)
      XCTAssertThrowsError(try file.export([], to: target))
      XCTAssertThrowsError(try file.export([], to: alias.appending(path: target.lastPathComponent)))
      XCTAssertEqual(try Data(contentsOf: target), before)
    }
  }

  func testMergeRetainsConflictsAndRepeatingAfterReopenAddsNothing() async throws {
    let directory = try temporaryDirectory()
    let live = directory.appending(path: "live.json")
    let backup = directory.appending(path: "backup.json")
    let common = Snippet(title: "Unchanged", body: "shared")
    let local = Snippet(title: "Script", body: "local")
    let incoming = Snippet(
      id: local.id, title: "Script", body: "incoming", tags: ["Imported"], pinned: true,
      icon: .terminal, folder: "Tools", fileExtension: "sh")
    let new = Snippet(title: "New", body: "fresh")
    try SnippetFile(url: live).save([common, local])
    try SnippetFile(url: backup).save([incoming, common, new])
    let bytes = try Data(contentsOf: backup)
    let library = Library(url: live)
    XCTAssertEqual(try library.mergeBackup(from: backup), 2)
    XCTAssertEqual(library.items.count, 4)
    XCTAssertTrue(library.items.contains(common))
    XCTAssertTrue(library.items.contains(local))
    XCTAssertTrue(library.items.contains(new))
    let copy = try XCTUnwrap(library.items.first { $0.body == incoming.body })
    XCTAssertNotEqual(copy.id, local.id)
    XCTAssertEqual(copy.title, incoming.title)
    XCTAssertEqual(copy.tags, incoming.tags)
    XCTAssertEqual(copy.pinned, incoming.pinned)
    XCTAssertEqual(copy.icon, incoming.icon)
    XCTAssertEqual(copy.folder, incoming.folder)
    XCTAssertEqual(copy.fileExtension, incoming.fileExtension)
    let reopened = Library(url: live)
    XCTAssertEqual(reopened.items, library.items)
    XCTAssertEqual(try reopened.mergeBackup(from: backup), 0)
    XCTAssertEqual(reopened.items, library.items)
    XCTAssertEqual(try Data(contentsOf: backup), bytes)
  }

  func testCanonicallyEquivalentSourceBytesSurviveIdentityConflict() async throws {
    let directory = try temporaryDirectory()
    let live = directory.appending(path: "live.json")
    let backup = directory.appending(path: "backup.json")
    let local = Snippet(title: "Literal", body: "é")
    var other = local
    other.body = "e\u{301}"
    try SnippetFile(url: live).save([local])
    try SnippetFile(url: backup).save([other])
    let library = Library(url: live)
    XCTAssertEqual(try library.mergeBackup(from: backup), 1)
    XCTAssertEqual(try library.mergeBackup(from: backup), 0)
    let rows = try XCTUnwrap(SnippetFile(url: live).load())
    XCTAssertEqual(
      Set(rows.map { Data($0.body.utf8) }), [Data(local.body.utf8), Data(other.body.utf8)])
  }

  func testHistoryOnlyConflictPreservesBothVersionsAcrossRepeatedMerge() async throws {
    let directory = try temporaryDirectory()
    let live = directory.appending(path: "live.json")
    let backup = directory.appending(path: "backup.json")
    let current = Snippet(title: "Same", body: "same current text")
    var prior = current
    prior.body = "unique historical content"
    var withHistory = current
    withHistory.recordEdit(from: prior)
    try SnippetFile(url: live).save([current])
    try SnippetFile(url: backup).save([withHistory])
    let library = Library(url: live)
    XCTAssertEqual(try library.mergeBackup(from: backup), 1)
    XCTAssertEqual(try library.mergeBackup(from: backup), 0)
    let rows = try XCTUnwrap(SnippetFile(url: live).load())
    XCTAssertEqual(rows.count, 2)
    XCTAssertTrue(rows.contains(current))
    let copy = try XCTUnwrap(rows.first { $0.id != current.id })
    XCTAssertEqual(copy.history, withHistory.history)
  }

  func testInvalidBackupAndStaleSessionCannotReplaceLiveData() async throws {
    let directory = try temporaryDirectory()
    let live = directory.appending(path: "live.json")
    let backup = directory.appending(path: "backup.json")
    let original = Snippet(title: "Keep", body: "original")
    let writer = SnippetFile(url: live)
    try writer.save([original])
    let library = Library(url: live)
    let before = try Data(contentsOf: live)
    try Data(#"{"version":999,"snippets":[]}"#.utf8).write(to: backup)
    XCTAssertThrowsError(try library.mergeBackup(from: backup))
    XCTAssertEqual(try Data(contentsOf: live), before)
    XCTAssertEqual(library.items, [original])
    let incoming = Snippet(title: "Incoming", body: "new")
    let external = Snippet(title: "Other writer", body: "external")
    try writer.export([incoming], to: backup)
    try writer.save([external])
    XCTAssertThrowsError(try library.mergeBackup(from: backup))
    XCTAssertEqual(library.items, [original])
    XCTAssertEqual(try SnippetFile(url: live).load(), [external])
  }
}
