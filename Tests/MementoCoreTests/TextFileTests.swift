import Foundation
import MementoCore
import XCTest

final class TextFileTests: XCTestCase {
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }
    return url
  }

  func testSameStemFilesRemainDistinctInSearch() throws {
    let dir = try directory()
    let items = try ["config.py", "config.rb"].map { name in
      let url = dir.appendingPathComponent(name)
      try Data("# settings".utf8).write(to: url)
      let item = try TextFile.read(url)
      XCTAssertEqual(item.displayTitle, name)
      return item
    }
    XCTAssertEqual(Search.results(items, query: "config.py"), [items[0]])
    XCTAssertEqual(Search.results(items, query: ".rb"), [items[1]])
  }

  func testLiteralBytesSurviveImportLibraryCodingAndExport() throws {
    let directory = try directory()
    let bytes = Data([0xef, 0xbb, 0xbf]) + Data("# A\r\n\t👩🏽‍💻 e\u{301}  \r\n\n".utf8)
    for (ext, icon) in [
      ("MD", Snippet.Icon.docs), ("txt", .writing), ("swift", .code), ("py", .code),
    ] {
      let name = "Build.v2." + ext
      let source = directory.appendingPathComponent(name)
      try bytes.write(to: source)
      let item = try TextFile.read(source)
      XCTAssertEqual(item.title, "Build.v2")
      XCTAssertEqual(item.icon, icon)
      XCTAssertEqual(item.fileExtension, ext)
      XCTAssertEqual(Data(item.body.utf8), bytes)
      let reopened = try JSONDecoder().decode(Snippet.self, from: JSONEncoder().encode(item))
      XCTAssertEqual(TextFile.suggestedFilename(for: reopened), name)
      let target = directory.appendingPathComponent("copy." + ext)
      try TextFile.write(reopened, to: target)
      XCTAssertEqual(try Data(contentsOf: target), bytes)
    }
  }

  func testExtensionlessEmptyFile() throws {
    let url = try directory().appendingPathComponent("Makefile")
    try Data().write(to: url)
    let item = try TextFile.read(url)
    XCTAssertEqual(item.body, "")
    XCTAssertEqual(TextFile.suggestedFilename(for: item), "Makefile")
  }

  func testRejectsBinaryMalformedUTF8DirectoriesAndMissingFiles() throws {
    let directory = try directory()
    let url = directory.appendingPathComponent("bad.txt")
    XCTAssertThrowsError(try TextFile.read(directory))
    XCTAssertThrowsError(try TextFile.read(url))
    for bytes in [
      Data([65, 0, 66]), Data([0xc3, 0x28]), Data([1, 2, 3]), Data([0xff, 0xfe, 65, 0]),
    ] {
      try bytes.write(to: url)
      XCTAssertThrowsError(try TextFile.read(url))
      XCTAssertEqual(try Data(contentsOf: url), bytes)
    }
  }

  func testInvalidExportPreservesExistingDestinationAndWriteFailuresPropagate() throws {
    let directory = try directory()
    let url = directory.appendingPathComponent("existing.txt")
    let original = Data("original".utf8)
    try original.write(to: url)
    XCTAssertThrowsError(try TextFile.write(Snippet(title: "", body: "a\0b"), to: url))
    XCTAssertEqual(try Data(contentsOf: url), original)
    XCTAssertThrowsError(try TextFile.write(Snippet(title: "", body: "ok"), to: directory))
  }

  func testSuggestedNamesCannotEscapeOrExceedAComponent() {
    var item = Snippet(title: " .. ", body: "")
    XCTAssertEqual(TextFile.suggestedFilename(for: item), "Snippet.txt")
    item.title = "../a:b\\c\n" + String(repeating: "😀", count: 100)
    item.fileExtension = "../escape"
    let name = TextFile.suggestedFilename(for: item)
    XCTAssertLessThanOrEqual(name.utf8.count, 255)
    XCTAssertTrue(name.hasSuffix(".txt"))
    XCTAssertFalse(name.hasPrefix("."))
    XCTAssertNil(name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\\n")))
  }
}
