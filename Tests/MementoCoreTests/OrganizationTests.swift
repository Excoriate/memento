import Foundation
import MementoCore
import XCTest

final class OrganizationTests: XCTestCase {
  func testFolderPathsIncludeAncestorsAndRespectComponentBoundaries() {
    let child = Snippet(title: "", body: "", folder: " / Work // Tools / Git / ")
    let sibling = Snippet(title: "", body: "", folder: "Workshop")
    XCTAssertEqual(child.folder, "Work/Tools/Git")
    XCTAssertNil(Organization.folder(" /  //\n"))
    XCTAssertEqual(
      Organization.folders(in: [sibling, child, child]),
      [
        "Work", "Work/Tools", "Work/Tools/Git", "Workshop",
      ])
    XCTAssertTrue(Organization.contains(child, in: "Work"))
    XCTAssertTrue(Organization.contains(child, in: "Work/Tools/Git"))
    XCTAssertFalse(Organization.contains(sibling, in: "Work"))
    XCTAssertFalse(Organization.contains(child, in: " / "))
    XCTAssertFalse(Organization.contains(Snippet(title: "Root", body: ""), in: "Work"))
  }

  func testMoveAndLiftSubtreePreserveIdentityAndUnrelatedSiblings() {
    let direct = Snippet(title: "A", body: "1", folder: "Work")
    let child = Snippet(title: "B", body: "2", tags: ["Code"], pinned: true, folder: "Work/Git")
    let sibling = Snippet(title: "C", body: "3", folder: "Workshop")
    let items = [direct, child, sibling]
    let moved = Organization.moveFolder("Work", to: " Archive / Tools ", in: items)
    XCTAssertEqual(moved.map(\.folder), ["Archive/Tools", "Archive/Tools/Git", "Workshop"])
    var root = direct
    root.folder = nil
    var git = child
    git.folder = "Git"
    XCTAssertEqual(
      Organization.moveFolder("Archive/Tools", to: "", in: moved), [root, git, sibling])
  }

  func testTagParsingAndRenameMergeAcrossSnippetsThenRemove() {
    XCTAssertEqual(
      Organization.tags(" Swift UI, ,swift ui, C++,c++, Résumé, Resume "),
      [
        "Swift UI", "C++", "Résumé", "Resume",
      ])
    let items = [
      Snippet(title: "", body: "", tags: ["GO", "Code", "golang"]),
      Snippet(title: "", body: "", tags: ["Golang"]),
      Snippet(title: "", body: "", tags: ["Goose"]),
    ]
    let merged = Organization.renameTag("go", to: " GoLang ", in: items)
    XCTAssertEqual(merged.map(\.id), items.map(\.id))
    XCTAssertEqual(merged.map(\.tags), [["GoLang", "Code"], ["GoLang"], ["Goose"]])
    XCTAssertEqual(
      Organization.renameTag("GOLANG", to: " ", in: merged).map(\.tags),
      [
        ["Code"], [], ["Goose"],
      ])
    XCTAssertEqual(Organization.renameTag("missing", to: "GO", in: items), items)
  }

  func testRenameLeavesUnrelatedLegacyTagsUntouched() {
    let item = Snippet(title: "", body: "", tags: [" work ", "WORK", "draft"])
    let renamed = Organization.renameTag("Draft", to: "Ready", in: [item])
    XCTAssertEqual(renamed.first?.tags, [" work ", "WORK", "Ready"])
  }

  func testFolderSearchCombinesWithOtherTerms() {
    let match = Snippet(title: "Review", body: "", folder: "Work/Déploiement")
    let other = Snippet(title: "Review", body: "")
    XCTAssertEqual(Search.results([other, match], query: "deploi rvw"), [match])
    XCTAssertEqual(Search.results([other, match], query: "work/déploiement"), [match])
  }

  func testLegacyRecordOpensAtRootAndNewFolderSurvivesEncoding() throws {
    let json =
      #"{"id":"515CD898-11AE-4A53-93C0-B24399264400","title":"A","body":"B","tags":[],"pinned":true}"#
    var item = try JSONDecoder().decode(Snippet.self, from: Data(json.utf8))
    XCTAssertNil(item.folder)
    item.folder = "Work/Git"
    XCTAssertEqual(try JSONDecoder().decode(Snippet.self, from: JSONEncoder().encode(item)), item)
  }
}
