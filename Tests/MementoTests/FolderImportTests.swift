import Foundation
import MementoCore
import XCTest

@testable import Memento

@MainActor
final class FolderImportTests: XCTestCase {
  private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return directory
  }

  func testPreviewSkipsUnsafeAndUnsupportedFilesWithoutLosingValidNeighbors() async throws {
    let directory = try temporaryDirectory()
    let nested = directory.appending(path: "nested")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
    for name in ["review-plan.md", "README.md", ".hidden.md", "nested/private.md", "image.png"] {
      try Data(name.utf8).write(to: directory.appending(path: name))
    }
    try FileManager.default.createSymbolicLink(
      at: directory.appending(path: "linked.md"),
      withDestinationURL: nested.appending(path: "private.md"))
    try Data([0, 65]).write(to: directory.appending(path: "binary.md"))
    try Data([0xFF]).write(to: directory.appending(path: "invalid.md"))
    try Data("  \n".utf8).write(to: directory.appending(path: "blank.md"))
    let limit = Data(repeating: 65, count: 2 * 1024 * 1024)
    try limit.write(to: directory.appending(path: "limit.md"))
    try (limit + Data([65])).write(to: directory.appending(path: "large.md"))

    let files = try FolderImport.files(in: directory)
    XCTAssertEqual(files.map(\.id).sorted(), ["README.md", "limit.md", "review-plan.md"])
    let prompt = try XCTUnwrap(files.first { $0.id == "review-plan.md" })
    XCTAssertEqual(prompt.snippet.title.lowercased(), "review plan")
    XCTAssertEqual(prompt.snippet.fileExtension, "md")
    XCTAssertThrowsError(try FolderImport.files(in: directory.appending(path: "missing")))
  }

  func testImportPersistsExactBytesAndSkipsOnlySameFolderByteDuplicatesOnRetry() async throws {
    let directory = try temporaryDirectory()
    let first = Data("\u{FEFF}é\r\n{{task}}\t \r\n".utf8)
    let second = Data("\u{FEFF}e\u{301}\r\n{{task}}\t \r\n".utf8)
    try first.write(to: directory.appending(path: "one.md"))
    try first.write(to: directory.appending(path: "alias.md"))
    try second.write(to: directory.appending(path: "two.txt"))
    let files = try FolderImport.files(in: directory)
    let url = try temporaryDirectory().appending(path: "library.json")
    let library = Library(url: url)
    let prior = Snippet(
      title: "Earlier", body: String(decoding: first, as: UTF8.self), folder: "Other")
    let folder = "Work/Prompts"
    let additions = FolderImport.additions(
      files, folder: folder, tags: ["Review"], existing: [prior])
    XCTAssertTrue(library.store(additions + [prior], folders: [folder]))

    let reopened = Library(url: url)
    XCTAssertTrue(reopened.items.contains(prior))
    let imported = reopened.items.filter { $0.folder == folder }
    XCTAssertEqual(imported.count, 2)
    XCTAssertEqual(Set(imported.map { Data($0.body.utf8) }), [first, second])
    XCTAssertEqual(imported.map(\.tags), [["Review"], ["Review"]])
    let retry = try FolderImport.files(in: directory)
    XCTAssertTrue(
      FolderImport.additions(retry, folder: folder, tags: ["New"], existing: reopened.items).isEmpty
    )
  }
}
