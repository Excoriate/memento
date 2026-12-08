import Foundation
import MementoCore
import XCTest

@testable import Memento

@MainActor
final class LiveReloadTests: XCTestCase {
  private func location() throws -> URL {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: dir) }
    return dir.appending(path: "library.json")
  }

  func testDelayedEditOpensCurrentRecordAndIgnoresDeletedRows() async throws {
    let url = try location()
    let writer = SnippetFile(url: url)
    var row = Snippet(title: "Before", body: "old")
    try writer.save([row])
    let app = Library(url: url)
    row.body = "new"
    try writer.save([row])
    app.edit(id: row.id)
    XCTAssertEqual(app.editing?.body, "new")
    app.editing = nil
    try writer.save([])
    app.edit(id: row.id)
    XCTAssertNil(app.editing)
  }

  func testFileAliasSharesTargetLockAndSurvivesAppSave() async throws {
    let real = try location()
    let alias = real.deletingLastPathComponent().appending(path: "alias.json")
    let manager = FileManager.default
    let writer = SnippetFile(url: real)
    try writer.save([])
    try manager.createSymbolicLink(atPath: alias.path, withDestinationPath: real.lastPathComponent)
    let app = Library(url: alias)
    XCTAssertFalse(app.blocked)
    let item = Snippet(title: "From app", body: "keep")
    XCTAssertTrue(app.save(item))
    XCTAssertEqual(
      try manager.destinationOfSymbolicLink(atPath: alias.path), real.lastPathComponent)
    XCTAssertFalse(manager.fileExists(atPath: alias.appendingPathExtension("lock").path))
    XCTAssertThrowsError(try writer.save([]))
    XCTAssertEqual(try writer.load(), [item])
    let lock = real.appendingPathExtension("lock")
    for destination in [alias, alias.appendingPathExtension("lock"), real, lock] {
      XCTAssertThrowsError(try app.file.export([], to: destination))
    }
    // A poisoned target lock must also stop the alias writer.
    try manager.removeItem(at: lock)
    try manager.createSymbolicLink(at: lock, withDestinationURL: real)
    XCTAssertFalse(app.store([]))
    XCTAssertEqual(try writer.load(), [item])
  }

  func testDanglingLibraryLinkIsNeverReplacedByFirstLaunch() async throws {
    let alias = try location()
    let manager = FileManager.default
    try manager.createSymbolicLink(atPath: alias.path, withDestinationPath: "missing.json")
    let app = Library(url: alias)
    XCTAssertTrue(app.blocked)
    XCTAssertFalse(app.store([]))
    XCTAssertEqual(try manager.destinationOfSymbolicLink(atPath: alias.path), "missing.json")
  }

  func testColdStartProtectsFutureFieldsAndAcceptsLegacyNulls() async throws {
    let url = try location()
    let id = UUID().uuidString.lowercased()
    let legacy =
      #"{"version":1,"snippets":[{"id":"\#(id)","title":"Old","body":"A","tags":[],"pinned":false,"note":null}]}"#
    try Data(legacy.utf8).write(to: url)
    let app = Library(url: url)
    XCTAssertFalse(app.blocked)
    XCTAssertEqual(app.items.first?.id.uuidString.lowercased(), id)
    XCTAssertEqual(try Data(contentsOf: url), Data(legacy.utf8))
    let future = Data(legacy.replacingOccurrences(of: "note", with: "futureField").utf8)
    try future.write(to: url)
    let blocked = Library(url: url)
    XCTAssertTrue(blocked.blocked)
    XCTAssertFalse(blocked.store([]))
    XCTAssertThrowsError(try GitHubSync.readLibrary(future))
    XCTAssertEqual(try Data(contentsOf: url), future)
  }

  func testPrivateFilesStayOwnerOnlyAndFailedReplacementCleansUp() async throws {
    let url = try location()
    let directory = url.deletingLastPathComponent()
    let manager = FileManager.default
    try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
    let app = Library(url: url)
    func mode(_ path: URL) throws -> Int {
      let attributes = try manager.attributesOfItem(atPath: path.path)
      return try XCTUnwrap(attributes[.posixPermissions] as? Int)
    }
    XCTAssertEqual(try mode(url), 0o600)
    try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    XCTAssertTrue(app.store([]))
    XCTAssertEqual(try mode(url), 0o600)
    let sync = GitHubSync(library: app, directory: directory)
    try sync.configure(GitHubRepository(id: 1, name: "test/repo", branch: "main", isPrivate: true))
    XCTAssertEqual(try mode(directory.appending(path: "GitHub/connection.json")), 0o600)
    let backup = directory.appending(path: "backup.json")
    try app.file.export([], to: backup)
    XCTAssertEqual(try mode(backup), 0o600)
    let child = directory.appending(path: "existing")
    try manager.createDirectory(at: child, withIntermediateDirectories: false)
    let before = try manager.contentsOfDirectory(atPath: directory.path).sorted()
    XCTAssertThrowsError(try SnippetFile.writePrivate(Data("private".utf8), to: child))
    XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path).sorted(), before)
  }

  func testRefreshAdoptsAgentAdditionsWithoutChangingDraftOrSelection() async throws {
    let url = try location()
    let original = Snippet(title: "Editing", body: "old", tags: ["Work"], folder: "Tasks")
    let agent = SnippetFile(url: url)
    try agent.save([original])
    let app = Library(url: url)
    app.folder = "Tasks"
    app.selectedTags = ["Work"]
    app.query = "Editing"
    app.editing = original
    var draft = original
    draft.body = "unsaved"
    let added = Snippet(title: "Added", body: "agent")
    try agent.save([added, original], folders: ["Empty"])
    app.refreshFromDisk()
    app.refreshFromDisk()
    XCTAssertEqual(app.items, [added, original])
    XCTAssertEqual(app.folders, ["Empty", "Tasks"])
    XCTAssertEqual(app.current, original)
    XCTAssertEqual(app.query, "Editing")
    XCTAssertEqual(app.selectedTags, ["Work"])
    XCTAssertEqual(app.folder, "Tasks")
    XCTAssertEqual(app.editing, original)
    XCTAssertFalse(app.draftConflict)
    XCTAssertTrue(app.save(draft))
    let reopened = Library(url: url)
    XCTAssertEqual(reopened.items.map(\.body), ["agent", "unsaved"])
    XCTAssertEqual(reopened.savedFolders, ["Empty"])
  }

  func testMissedNotificationAndByteOnlyEditRequireSeparateCopy() async throws {
    let url = try location()
    let original = Snippet(title: "Same", body: "old", note: "é")
    let agent = SnippetFile(url: url)
    try agent.save([original])
    let app = Library(url: url)
    app.editing = original
    var draft = original
    draft.body = "local"
    var changed = original
    changed.note = "e\u{301}"
    XCTAssertEqual(changed, original)
    try agent.save([changed])
    let external = try Data(contentsOf: url)
    XCTAssertFalse(app.save(draft))
    XCTAssertTrue(app.draftConflict)
    XCTAssertEqual(app.editing, original)
    app.deleteIfUnchanged(original)
    app.pin(original)
    XCTAssertEqual(try Data(contentsOf: url), external)
    XCTAssertTrue(app.saveDraftCopy(draft))
    XCTAssertNil(app.editing)
    let rows = Library(url: url).items
    XCTAssertEqual(rows.map(\.body), ["local", "old"])
    XCTAssertNotEqual(rows.first?.id, original.id)
    XCTAssertEqual(rows.first?.history.map(\.body), ["old"])
    XCTAssertTrue(Library.identical(rows.last, changed))
  }

  func testExternalDeletionCannotBeSilentlyUndoneByOpenDraft() async throws {
    let url = try location()
    let original = Snippet(title: "Removed", body: "old")
    let agent = SnippetFile(url: url)
    try agent.save([original])
    let app = Library(url: url)
    app.editing = original
    try agent.save([])
    app.refreshFromDisk()
    XCTAssertTrue(app.draftConflict)
    XCTAssertFalse(app.save(original))
    XCTAssertEqual(app.editing, original)
    XCTAssertEqual(try agent.load(), [])
  }

  func testInvalidOrMissingReplacementNeverAdvancesWriteBaseline() async throws {
    let url = try location()
    let original = Snippet(title: "Original", body: "old")
    try SnippetFile(url: url).save([original])
    let app = Library(url: url)
    try FileManager.default.removeItem(at: url)
    app.refreshFromDisk()
    XCTAssertFalse(app.store([]))
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    let future = Data(#"{"version":1,"snippets":[],"extra":"preserve"}"#.utf8)
    try future.write(to: url)
    let agent = SnippetFile(url: url)
    XCTAssertThrowsError(try agent.load())
    app.refreshFromDisk()
    XCTAssertEqual(app.items, [original])
    XCTAssertFalse(app.store([]))
    XCTAssertEqual(try Data(contentsOf: url), future)
    try SnippetFile.encode([]).write(to: url)
    app.refreshFromDisk()
    XCTAssertTrue(app.items.isEmpty)
    XCTAssertNoThrow(try app.file.checkUnchanged())
    try SnippetFile.encode([original]).write(to: url)
    XCTAssertFalse(app.store([]))
    XCTAssertEqual(try agent.load(), [original])
  }
}
