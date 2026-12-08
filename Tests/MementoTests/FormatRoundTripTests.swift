import MementoCore
import SwiftUI
import XCTest

@testable import Memento

@MainActor final class FormatRoundTripTests: XCTestCase {
  func testFormatsAndNotes() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let live = dir.appending(path: "live.json")
    let lib = Library(url: live)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let samples: [(String, String, Syntax)] = [
      ("mJs", "\u{feff}const x = 'é e\u{301} 😀';\r\n", .javascript),
      ("md", "# Hello\r\n**bold**\t\n", .markdown),
      ("js", "let n = 2\n", .javascript), ("txt", "const n = 1", .plain),
      ("tf", "resource \"x\" \"y\" {}", .terraform),
      ("ts", "interface A {}", .typescript), ("rs", "fn main() {}", .rust),
      ("py", "def hello(): pass", .python),
      ("json", "{\"value\":true}", .json), ("yaml", "key: value", .yaml),
      ("mmd", "flowchart TD\n A --> B", .mermaid),
    ]
    for (ext, content, expected) in samples {
      let input = dir.appending(path: "input." + ext)
      let bytes = Data(content.utf8)
      try bytes.write(to: input)
      lib.importText(from: [input])
      var item = try XCTUnwrap(lib.current)
      XCTAssertEqual(item.displayTitle, input.lastPathComponent)
      XCTAssertEqual(TextFile.suggestedFilename(for: item), input.lastPathComponent)
      let syntax = Syntax(fileExtension: item.fileExtension)
      XCTAssertEqual(syntax, expected)
      let preview = syntax.preview(item.body)
      XCTAssertEqual(Data(String(preview.characters).utf8), bytes)
      XCTAssertEqual(preview.runs.contains { $0.foregroundColor != nil }, expected != .plain, ext)
      item.note = "café-" + ext + "-rare-note"
      XCTAssertTrue(lib.save(item))
      let reopened = Library(url: live)
      reopened.query = "cafe-" + ext + "-rare-note"
      XCTAssertEqual(reopened.results.map(\.id), [item.id])
      let found = try XCTUnwrap(reopened.current)
      XCTAssertTrue(found.history.isEmpty)
      XCTAssertTrue(reopened.copy(found, to: board))
      XCTAssertEqual(board.data(forType: .string), bytes)
      let out = dir.appending(path: "out." + ext)
      try TextFile.write(found, to: out)
      XCTAssertEqual(try Data(contentsOf: out), bytes)
    }
  }
}
