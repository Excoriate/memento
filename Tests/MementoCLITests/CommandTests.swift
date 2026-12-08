import Foundation
import MementoCore
import XCTest

final class CommandTests: XCTestCase {
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: directory)
  }

  private var library: URL { directory.appending(path: "library.json") }

  private func runCLI(_ arguments: [String], input: Data = Data(), status: Int32 = 0) throws -> Data
  {
    let source = directory.appending(path: "stdin")
    try input.write(to: source)
    let handle = try FileHandle(forReadingFrom: source)
    defer { try? handle.close() }
    let process = Process()
    process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
      .appending(path: "memento-cli")
    process.environment = ["MEMENTO_LIBRARY": library.path]
    process.arguments = arguments
    process.standardInput = handle
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    XCTAssertEqual(
      process.terminationStatus, status, String(decoding: bytes.prefix(512), as: UTF8.self))
    return bytes
  }

  private func json(_ arguments: [String], input: Data = Data(), status: Int32 = 0) throws
    -> [String: Any]
  {
    let bytes = try runCLI(["--json"] + arguments, input: input, status: status)
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    XCTAssertEqual(envelope["schemaVersion"] as? Int, 1)
    XCTAssertEqual(envelope["ok"] as? Bool, status == 0)
    return try XCTUnwrap(envelope[status == 0 ? "data" : "error"] as? [String: Any])
  }

  func testAgentRoundTripAndRetryAcrossProcesses() throws {
    let body = Data("\u{FEFF}echo 'e\u{301}'\r\n{{?name}}  ".utf8)
    let add = [
      "add", "--title", "Review", "--folder", "Work / PR", "--format", "sh", "--tag", "Git",
    ]
    let created = try json(add, input: body)
    XCTAssertEqual(created["created"] as? Bool, true)
    let item = try XCTUnwrap(created["item"] as? [String: Any])
    let id = try XCTUnwrap(item["id"] as? String)
    XCTAssertNil(item["body"])
    let original = try Data(contentsOf: library)
    let retry = try json(add + ["--tag", "GIT"], input: body)
    XCTAssertEqual(retry["created"] as? Bool, false)
    let collision = try json(add, input: Data("\u{FEFF}echo 'é'\r\n{{?name}}  ".utf8), status: 4)
    XCTAssertEqual(collision["code"] as? String, "conflict")
    XCTAssertEqual(try Data(contentsOf: library), original)
    let hits = try XCTUnwrap(json(["search", "git name"])["items"] as? [[String: Any]])
    XCTAssertEqual(hits.count, 1)
    XCTAssertEqual(hits.first?["id"] as? String, id)
    XCTAssertEqual(hits.first?["folder"] as? String, "Work/PR")
    XCTAssertNil(hits.first?["body"])
    XCTAssertEqual(try runCLI(["get", id, "--raw"]), body)
    // JSONSerialization strips a leading BOM from decoded string values on macOS.
    struct Response: Decodable {
      struct Detail: Decodable {
        struct Item: Decodable { let body: String }
        let item: Item
      }
      let data: Detail
    }
    let response = try JSONDecoder().decode(Response.self, from: runCLI(["get", id, "--json"]))
    XCTAssertEqual(Data(response.data.item.body.utf8), body)
  }

  func testOverridePreservesEmptyFoldersAndNeverSeedsOnRead() throws {
    XCTAssertEqual(try json(["status"])["exists"] as? Bool, false)
    let target = directory.appending(path: "other.json")
    try SnippetFile(url: target).save([], folders: ["Empty"])
    let input = directory.appending(path: "body")
    try Data("example".utf8).write(to: input)
    _ = try json(["add", "--library", target.path, "--title", "Example", "--file", input.path])
    let file = SnippetFile(url: target)
    XCTAssertEqual(try file.load()?.first?.body, "example")
    XCTAssertEqual(file.folders, ["Empty"])
    XCTAssertFalse(FileManager.default.fileExists(atPath: library.path))
  }

  func testFailuresLeaveLibraryIntact() throws {
    let add = ["add", "--title", "Test"]
    _ = try json(add, input: Data([255]), status: 1)
    _ = try json(add, input: Data(repeating: 65, count: 1_048_577), status: 2)
    _ = try json(["get", UUID().uuidString], status: 3)
    _ = try json(["get", UUID().uuidString, "--raw"], status: 2)
    XCTAssertFalse(FileManager.default.fileExists(atPath: library.path))
    for content in ["broken", #"{"version":1,"snippets":[],"future":true}"#] {
      let bytes = Data(content.utf8)
      try bytes.write(to: library)
      _ = try json(add, input: Data("text".utf8), status: 1)
      XCTAssertEqual(try Data(contentsOf: library), bytes)
    }
  }
}
