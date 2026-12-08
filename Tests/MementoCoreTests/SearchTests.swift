import MementoCore
import XCTest

final class SearchTests: XCTestCase {
  func testBlankQueryKeepsOrderWithinPinGroups() {
    let a = Snippet(title: "Z", body: "")
    let b = Snippet(title: "Y", body: "", pinned: true)
    let c = Snippet(title: "A", body: "", pinned: true)
    XCTAssertEqual(Search.results([a, b, c], query: " \n\t "), [b, c, a])
  }

  func testRelevanceBeatsPinsAndTiesKeepLibraryOrder() {
    let exact = Snippet(title: "Review", body: "")
    let first = Snippet(title: "Review Z", body: "")
    let second = Snippet(title: "Review A", body: "")
    let pinned = Snippet(title: "Notes", body: "Please review", pinned: true)
    XCTAssertEqual(
      Search.results([pinned, first, second, exact], query: "REVIEW"),
      [exact, first, second, pinned]
    )
  }

  func testPinsBreakEqualSearchScoresWithoutReorderingOtherMatches() {
    let ordinary = Snippet(title: "Review", body: "first")
    let pinned = Snippet(title: "Review", body: "second", pinned: true)
    let alsoPinned = Snippet(title: "Review", body: "third", pinned: true)
    XCTAssertEqual(
      Search.results([ordinary, pinned, alsoPinned], query: "review"),
      [pinned, alsoPinned, ordinary])
  }

  func testInitialsBeatScatteredLettersAndIncludeCamelCase() {
    let scattered = Snippet(title: "Parser", body: "")
    let words = Snippet(title: "Pull Request Review", body: "")
    let camel = Snippet(title: "patchRunner", body: "")
    XCTAssertEqual(
      Search.results([scattered, words, camel], query: "pr"), [words, camel, scattered])
  }

  func testTermsCanSpanFieldsButAllMustMatch() {
    let item = Snippet(title: "Déboguer", body: "Use git diff --stat", tags: ["SwiftUI"])
    let missing = Snippet(title: item.title, body: item.body)
    XCTAssertEqual(Search.results([missing, item], query: "  SWUI\tdbgr --stat "), [item])
    XCTAssertTrue(Search.results([item], query: "rgbed").isEmpty)
  }

  func testBodyPreservesLiteralPunctuationAndRejectsScatteredMatches() {
    let item = Snippet(title: "Build", body: "Use C++ and check references")
    XCTAssertEqual(Search.results([item], query: "c++"), [item])
    XCTAssertTrue(Search.results([item], query: "ucr").isEmpty)
  }
}
