import Foundation
import MementoCore
import XCTest

final class SnippetFileTests: XCTestCase {
  private func temporaryURL() -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    addTeardownBlock {
      if FileManager.default.fileExists(atPath: directory.path) {
        try FileManager.default.removeItem(at: directory)
      }
    }
    return directory.appendingPathComponent("library.json")
  }

  func testMissingRoundTripAndExplicitEmptyLibrary() throws {
    let url = temporaryURL()
    let file = SnippetFile(url: url)
    XCTAssertNil(try file.load())
    let items = [
      Snippet(
        title: "Résumé", body: " \t👩🏽‍💻\r\n\u{65}\u{301}\n  ", tags: ["Go", "C++"], pinned: true),
      Snippet(title: "Résumé", body: "echo \"$HOME\""),
    ]
    try file.save(items)
    let reopened = try XCTUnwrap(SnippetFile(url: url).load())
    XCTAssertEqual(reopened, items)
    let restored = try XCTUnwrap(reopened.first)
    XCTAssertEqual(Array(restored.body.utf8), Array(items[0].body.utf8))
    try file.save([])
    XCTAssertEqual(try SnippetFile(url: url).load(), [])
  }

  func testBadDataAndUnknownVersionSurviveFailedOpen() throws {
    let url = temporaryURL()
    try SnippetFile(url: url).save([])
    for contents in ["{", #"{"version":99,"snippets":[]}"#] {
      let bytes = Data(contents.utf8)
      try bytes.write(to: url)
      XCTAssertThrowsError(try SnippetFile(url: url).load())
      XCTAssertEqual(try Data(contentsOf: url), bytes)
    }
  }

  func testRejectsAmbiguousOrOversizedHistoryWithoutChangingInput() throws {
    let url = temporaryURL()
    try SnippetFile(url: url).save([Snippet(title: "Example", body: "current")])
    let original = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    var item = try XCTUnwrap((original["snippets"] as? [[String: Any]])?.first)
    func revision(_ body: String, id: UUID = UUID()) -> [String: Any] {
      ["id": id.uuidString, "body": body, "replacedAt": 0]
    }
    let id = UUID()
    for history in [
      [revision("A", id: id), revision("B", id: id)],
      [revision("current")], [revision("A"), revision("A")],
      (0...10).map { revision(String($0)) },
    ] {
      item["previousBodies"] = history
      let bytes = try JSONSerialization.data(withJSONObject: ["version": 1, "snippets": [item]])
      try bytes.write(to: url)
      XCTAssertThrowsError(try SnippetFile(url: url).load()) { error in
        XCTAssertTrue(error.localizedDescription.contains("invalid version history"))
        XCTAssertTrue(error.localizedDescription.contains("backup"))
      }
      XCTAssertEqual(try Data(contentsOf: url), bytes)
    }
  }

  func testDuplicateIdentityCannotReplaceGoodLibrary() throws {
    let file = SnippetFile(url: temporaryURL())
    let item = Snippet(title: "Prompt", body: "Original")
    try file.save([item])
    XCTAssertThrowsError(try file.save([item, item]))
    XCTAssertEqual(try file.load(), [item])
  }

  func testFilesystemFailurePropagates() throws {
    let url = temporaryURL()
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let file = SnippetFile(url: url)
    XCTAssertThrowsError(try file.load())
    XCTAssertThrowsError(try file.save([]))
  }
}

extension SnippetFileTests {
  func testStaleSessionCannotEraseAdditionOrRetryOverNewerBytes() throws {
    let url = temporaryURL()
    let first = SnippetFile(url: url)
    let second = SnippetFile(url: url)
    let original = Snippet(title: "A", body: "old")
    let added = Snippet(title: "B", body: "new")
    try first.save([original])
    XCTAssertEqual(try second.load(), [original])
    try first.save([original, added])
    XCTAssertThrowsError(try second.save([]))
    XCTAssertThrowsError(try second.save([]))
    XCTAssertEqual(try second.load(), [original, added])
    try second.save([added])
    XCTAssertEqual(try first.load(), [added])
  }

  func testFutureReplacementAndDeletionRejectSaveButRestoringBaselineAllowsRetry() throws {
    let url = temporaryURL()
    let file = SnippetFile(url: url)
    try file.save([])
    let previous = try Data(contentsOf: url)
    let future = Data(#"{"version":99,"snippets":[]}"#.utf8)
    try future.write(to: url, options: .atomic)
    XCTAssertThrowsError(try file.save([]))
    XCTAssertThrowsError(try SnippetFile(url: url).loadOrCreate([]))
    XCTAssertEqual(try Data(contentsOf: url), future)
    try FileManager.default.removeItem(at: url)
    XCTAssertThrowsError(try file.save([]))
    try previous.write(to: url)
    let draft = Snippet(title: "Retry", body: "keep me")
    try file.save([draft])
    XCTAssertEqual(try SnippetFile(url: url).load(), [draft])
  }

  func testConcurrentFirstLaunchAdoptsOneSeed() async throws {
    let url = temporaryURL()
    let observed = try await withThrowingTaskGroup(of: [Snippet].self) { group in
      for index in 0..<12 {
        group.addTask {
          try SnippetFile(url: url).loadOrCreate([Snippet(title: "Seed", body: String(index))])
        }
      }
      var results: [[Snippet]] = []
      for try await result in group { results.append(result) }
      return results
    }
    let saved = try XCTUnwrap(SnippetFile(url: url).load())
    XCTAssertEqual(saved.count, 1)
    XCTAssertEqual(observed, Array(repeating: saved, count: 12))
  }
}
