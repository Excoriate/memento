import Foundation
import MementoCore
import XCTest

final class SyncMergeTests: XCTestCase {
  private let original = Snippet(title: "Example", body: "before")

  func testOrderAndIndependentChanges() throws {
    let a = original
    let b = Snippet(title: "B", body: "before")
    let c = Snippet(title: "C", body: "added here")
    let d = Snippet(title: "D", body: "added elsewhere")
    var editedA = a
    editedA.pinned = true
    var editedB = b
    editedB.tags = ["Updated"]
    let result = try SyncMerge.merge(
      base: [a, b], local: [b, c, editedA], remote: [a, editedB, d])
    XCTAssertEqual(result, [editedB, c, editedA, d])
    XCTAssertEqual(try SyncMerge.merge(base: [a], local: [editedA], remote: [editedA]), [editedA])
  }

  func testDeletionAgainstUnchangedAndEditedInBothDirections() throws {
    var edit = original
    edit.fileExtension = "tf"
    for (survivors, expected) in [([], []), ([original], []), ([edit], [edit])] {
      XCTAssertEqual(try SyncMerge.merge(base: [original], local: survivors, remote: []), expected)
      XCTAssertEqual(try SyncMerge.merge(base: [original], local: [], remote: survivors), expected)
    }
  }

  func testConflictsSurviveRetryOnEitherSideAndKeepIntentionalDuplicates() throws {
    var local = original
    local.body = "here"
    var remote = original
    remote.body = "there"
    remote.note = "remote note"
    remote.recordEdit(from: original)
    let unrelated = remote.identified(by: UUID())
    let here = [local, unrelated]
    let there = [remote]
    for base in [[], [original]] {
      let result = try SyncMerge.merge(base: base, local: here, remote: there)
      XCTAssertEqual(result.count, 3)
      XCTAssertEqual(Array(result.prefix(2)), here)
      let copy = try XCTUnwrap(result.last)
      XCTAssertFalse(here.map(\.id).contains(copy.id))
      XCTAssertEqual(copy.identified(by: remote.id), remote)
      let saved = try SnippetFile.decode(SnippetFile.encode(result))
      XCTAssertEqual(try SyncMerge.merge(base: base, local: saved, remote: there), result)
      XCTAssertEqual(try SyncMerge.merge(base: base, local: here, remote: saved), result)
      var changedCopy = copy
      changedCopy.title = "Keep this too"
      let retried = try SyncMerge.merge(base: base, local: here + [changedCopy], remote: there)
      XCTAssertEqual(Array(retried.prefix(3)), here + [changedCopy])
      XCTAssertEqual(retried.count, 4)
      XCTAssertEqual(try XCTUnwrap(retried.last).identified(by: remote.id), remote)
    }
  }

  func testEquivalentUnicodeStillDiffersInBodyNotesAndHistory() throws {
    var before = original
    before.body = "é"
    var a = before
    a.body = "current"
    a.note = "é"
    a.recordEdit(from: before)
    let composed = try SnippetFile.encode([a])
    for key in ["body", "note", "history"] {
      var left = a
      var right = a
      switch key {
      case "body":
        left.body = "Å"
        right.body = "A\u{30A}"
      case "note":
        right.note = "e\u{301}"
      default:
        let json = String(decoding: composed, as: UTF8.self)
          .replacingOccurrences(of: "é", with: "e\u{301}")
        right = try XCTUnwrap(SnippetFile.decode(Data(json.utf8)).first)
        right.note = left.note
      }
      XCTAssertEqual(left, right, "The fixture must fool ordinary Swift equality")
      let expected = try SnippetFile.encode([right])
      XCTAssertNotEqual(try SnippetFile.encode([left]), expected)
      XCTAssertEqual(
        try SnippetFile.encode(SyncMerge.merge(base: [left], local: [left], remote: [right])),
        expected)
      let both = try SyncMerge.merge(base: [], local: [left], remote: [right])
      XCTAssertEqual(both.count, 2)
      XCTAssertEqual(
        try SnippetFile.encode([XCTUnwrap(both.last).identified(by: right.id)]), expected)
    }
  }

  func testRejectsDuplicateIDsAndUnknownFormats() throws {
    let duplicates = [original, original]
    XCTAssertThrowsError(try SyncMerge.merge(base: duplicates, local: [], remote: []))
    XCTAssertThrowsError(try SyncMerge.merge(base: [], local: duplicates, remote: []))
    XCTAssertThrowsError(try SyncMerge.merge(base: [], local: [], remote: duplicates))
    XCTAssertThrowsError(try SnippetFile.encode(duplicates))
    XCTAssertThrowsError(try SnippetFile.decode(Data(#"{"version":2,"snippets":[]}"#.utf8)))
  }

  func testCheckUnchangedDetectsEvenWhitespaceWithoutAdoptingIt() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = SnippetFile(url: url)
    try file.save([original])
    defer {
      try? FileManager.default.removeItem(at: url)
      try? FileManager.default.removeItem(at: url.appendingPathExtension("lock"))
    }
    try file.checkUnchanged()
    var bytes = try Data(contentsOf: url)
    bytes.append(0x20)
    try bytes.write(to: url)
    XCTAssertThrowsError(try file.checkUnchanged())
    XCTAssertThrowsError(try file.save([]))
    XCTAssertEqual(try Data(contentsOf: url), bytes)
  }
}
