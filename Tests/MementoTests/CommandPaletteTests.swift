import MementoCore
import XCTest

@testable import Memento

@MainActor
final class CommandPaletteTests: XCTestCase {
  func testCommandsSearchAcrossFiltersAndRevealExactDestination() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let library = Library(url: directory.appending(path: "library.json"))
    let first = Snippet(title: "Résumé", body: "first", tags: ["Résumé"])
    let second = Snippet(title: "Résumé", body: "second")
    XCTAssertTrue(library.store([first, second]))
    XCTAssertTrue(library.createFolder("Résumé"))
    library.query = "hidden"
    library.pinnedOnly = true
    library.selectedTags = ["other"]
    let create = try XCTUnwrap(PaletteCommand.results(in: library, query: "nf").first)
    XCTAssertEqual(create.id, .newFolder)
    create.id.apply(to: library) { _ in XCTFail("Unexpected app action") }
    XCTAssertTrue(library.creatingFolder)
    XCTAssertNil(library.editing)
    library.creatingFolder = false
    XCTAssertTrue(PaletteCommand.results(in: library, query: "absent command").isEmpty)
    let duplicates = PaletteCommand.results(in: library, query: "resume").filter {
      $0.id == .snippet(first.id) || $0.id == .snippet(second.id)
    }
    XCTAssertEqual(Set(duplicates.map(\.detail)).count, 2)
    let ids = PaletteCommand.results(in: library, query: "resume").map(\.id)
    XCTAssertEqual(
      Set(ids), [.folder("Résumé"), .tag("Résumé"), .snippet(first.id), .snippet(second.id)])
    PaletteCommand.ID.snippet(second.id).apply(to: library) { _ in
      XCTFail("Unexpected app action")
    }
    XCTAssertEqual(library.current?.id, second.id)
    PaletteCommand.ID.tag("Résumé").apply(to: library) { _ in XCTFail("Unexpected app action") }
    XCTAssertEqual(library.results.map(\.id), [first.id])
    PaletteCommand.ID.folder("Résumé").apply(to: library) { _ in XCTFail("Unexpected app action") }
    XCTAssertEqual(library.folder, "Résumé")
    XCTAssertTrue(library.results.isEmpty)
    XCTAssertTrue(library.selectedTags.isEmpty)
    PaletteCommand.ID.newSnippet.apply(to: library) { _ in XCTFail("Unexpected app action") }
    XCTAssertEqual(library.editing?.folder, "Résumé")
    XCTAssertFalse(PaletteCommand.results(in: library, query: "").contains { $0.id == .newFolder })
  }

  func testFuzzyActionRankingAndNoMatches() async {
    XCTAssertGreaterThan(Search.commandScore("nf", in: "New Folder"), 0)
    XCTAssertGreaterThan(
      Search.commandScore("new folder", in: "New Folder"),
      Search.commandScore("new folder", in: "New Folder Here"))
    XCTAssertEqual(Search.commandScore("new absent", in: "New Folder"), 0)
  }
}
