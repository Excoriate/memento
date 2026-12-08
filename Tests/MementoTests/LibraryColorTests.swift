import XCTest

@testable import Memento

final class LibraryColorTests: XCTestCase {
  func testTagIdentityAndVariety() {
    XCTAssertEqual(LibraryColor.tag("Café"), LibraryColor.tag("Cafe\u{301}"))
    XCTAssertEqual(LibraryColor.tag("Swift"), LibraryColor.tag(" swift "))
    XCTAssertGreaterThan(
      Set(["Goated", "Prompts", "Swift", "Review", "Tools"].map(LibraryColor.tag)).count, 2)
  }

  @MainActor func testFolderColorsSurviveRestartMoveAndReset() throws {
    let name = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
    let url = FileManager.default.temporaryDirectory.appending(path: name)
    defer {
      prefs.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: url)
    }
    let file = url.appending(path: "library.json")
    let library = Library(url: file, preferences: prefs)
    XCTAssertTrue(library.createFolder("A/B"))
    library.setColor(.teal, for: "A/B")
    XCTAssertTrue(library.moveFolder("A", to: "C"))
    let reopened = Library(url: file, preferences: prefs)
    XCTAssertEqual(reopened.colors, ["C/B": .teal])
    reopened.setColor(nil, for: "C/B")
    XCTAssertTrue(Library(url: file, preferences: prefs).colors.isEmpty)
  }

  func testMergePreservesDestinationAndRemovalLiftsChildren() {
    XCTAssertEqual(
      LibraryColor.moving(["A": .red, "A/B": .green, "B": .blue], from: "A", to: ""), ["B": .blue])
    XCTAssertEqual(
      LibraryColor.moving(["A": .red, "A/B": .green], from: "A", to: ""), ["B": .green])
  }
}
