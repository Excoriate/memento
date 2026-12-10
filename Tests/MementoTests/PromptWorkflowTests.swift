import AppKit
import MementoCore
import XCTest

@testable import Memento

@MainActor
final class PromptWorkflowTests: XCTestCase {
  private let source = Snippet(
    title: "Plan", body: "<!-- memento:form -->\n# Café\n{{?Goal}}\n", tags: ["Work"], pinned: true,
    icon: .prompt, folder: "Tasks", fileExtension: "md")

  private func library() throws -> (Library, URL) {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "library.json")
    try SnippetFile(url: url).save([source])
    return (Library(url: url), url)
  }

  func testInsertFieldProtectsDirectiveAndReplacesSelectedUnicodeText() {
    let field = SyntaxEditor.Field()
    let source = PromptForm.formDirective + "\r\nReview 🪴"
    field.string = source
    field.setSelectedRange(NSRange(location: 0, length: 0))
    field.insertPromptField("{{?Goal}}")
    XCTAssertEqual(field.string, source + "\n{{?Goal}}")
    field.setSelectedRange((field.string as NSString).range(of: "🪴"))
    field.insertPromptField("{{?Component}}")
    XCTAssertEqual(field.string, PromptForm.formDirective + "\r\nReview {{?Component}}\n{{?Goal}}")
  }

  func testCommandStartsMarkdownDraftAndFormIndexTracksDiskChanges() async throws {
    let (library, url) = try library()
    XCTAssertEqual(library.formIDs, [source.id])
    library.folder = "Tasks"
    let command = try XCTUnwrap(
      PaletteCommand.results(in: library, query: "New Prompt").first { $0.id == .newPrompt })
    command.id.apply(to: library) { _ in XCTFail("Unexpected app action") }
    let draft = try XCTUnwrap(library.editing)
    XCTAssertEqual(draft.fileExtension, "md")
    XCTAssertEqual(draft.folder, "Tasks")
    let form = try XCTUnwrap(PromptForm(snippet: draft))
    XCTAssertFalse(form.isComplete([:]))
    XCTAssertTrue(form.fields.contains { !$0.required })
    XCTAssertFalse(PaletteCommand.results(in: library, query: "").contains { $0.id == .newPrompt })
    XCTAssertEqual(Library(url: url).items, [source])
    var literal = source
    literal.body = PromptForm.settingMode(.plain, in: literal.body)
    XCTAssertTrue(Library(url: url).save(literal))
    XCTAssertTrue(library.refreshFromDisk())
    XCTAssertTrue(library.formIDs.isEmpty)
    XCTAssertTrue(library.save(draft))
    XCTAssertEqual(library.formIDs, [draft.id])
  }

  func testCopyOnlyPreservesFileAndCopiesExactRenderedBytes() async throws {
    let (library, url) = try library()
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let before = try Data(contentsOf: url)
    let form = try XCTUnwrap(PromptForm(snippet: source))
    let body = form.render(["Goal": "  Cafe\u{301}\n🧪 {{?Goal}}  "])
    XCTAssertNil(library.finishPrompt(source, body: body, saveCopy: false, to: board))
    let copied = try XCTUnwrap(board.string(forType: .string))
    XCTAssertEqual(Data(copied.utf8), Data("# Café\n  Cafe\u{301}\n🧪 {{?Goal}}  \n".utf8))
    XCTAssertEqual(try Data(contentsOf: url), before)
  }

  func testSaveTwiceKeepsOriginalAndOpenEditorWhileUsingLatestMetadata() async throws {
    let (library, url) = try library()
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    library.edit(id: source.id)
    library.editing?.body = "Unfinished changes"
    library.query = "Plan"
    library.selected = source.id
    var renamed = source
    renamed.title = "Renamed"
    XCTAssertTrue(Library(url: url).save(renamed))
    for body in ["first", "second"] {
      XCTAssertNil(library.finishPrompt(source, body: body, saveCopy: true, to: board))
      XCTAssertEqual(board.string(forType: .string), body)
    }
    XCTAssertEqual(library.editing?.body, "Unfinished changes")
    XCTAssertTrue(library.draftConflict)
    XCTAssertEqual(library.query, "Plan")
    XCTAssertEqual(library.selected, source.id)
    let reopened = Library(url: url)
    XCTAssertEqual(reopened.items.first { $0.id == source.id }, renamed)
    let copies = reopened.items.filter { $0.id != source.id }
    XCTAssertEqual(Set(copies.map(\.id)).count, 2)
    XCTAssertEqual(copies.count, 2)
    XCTAssertEqual(copies.first { $0.body == "first" }?.title, "Renamed · Filled")
    XCTAssertEqual(copies.first { $0.body == "second" }?.title, "Renamed · Filled 2")
    for copy in copies {
      XCTAssertEqual(copy.folder, source.folder)
      XCTAssertEqual(copy.fileExtension, source.fileExtension)
      XCTAssertEqual(copy.tags, source.tags)
      XCTAssertEqual(copy.icon, source.icon)
      XCTAssertFalse(copy.pinned)
      XCTAssertTrue(copy.history.isEmpty)
    }
  }

  func testSavedAnswersThatLookLikeTemplatesStillCopyLiterally() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    for body in [
      "# Goal\n[Describe task]\n# Input\n[Paste here]", "<!-- memento:plain -->\r\nraw",
      "<!-- memento:form -->\nraw",
    ] {
      let (library, url) = try library()
      XCTAssertNil(library.finishPrompt(source, body: body, saveCopy: true, to: board))
      let reopened = Library(url: url)
      let saved = try XCTUnwrap(reopened.items.first { $0.id != source.id })
      XCTAssertEqual(PromptForm.mode(in: saved.body), .plain)
      XCTAssertEqual(reopened.formIDs, [source.id])
      guard !reopened.formIDs.contains(saved.id) else { continue }
      board.clearContents()
      XCTAssertTrue(reopened.use(saved, to: board, origin: nil))
      let copied = try XCTUnwrap(board.string(forType: .string))
      XCTAssertEqual(Data(copied.utf8), Data(body.utf8))
    }
  }

  func testEmptyOrStaleSubmissionLeavesClipboardAndDiskAlone() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    var respelled = source
    respelled.body = "<!-- memento:form -->\n# Cafe\u{301}\n{{?Goal}}\n"
    XCTAssertEqual(respelled.body, source.body)
    XCTAssertNotEqual(Data(respelled.body.utf8), Data(source.body.utf8))
    var retyped = source
    retyped.fileExtension = "txt"
    for (items, body) in [
      ([source], " \n"), ([respelled], "answer"), ([retyped], "answer"), ([], "answer"),
    ] {
      let (library, url) = try library()
      XCTAssertTrue(Library(url: url).store(items))
      let before = try Data(contentsOf: url)
      board.clearContents()
      XCTAssertTrue(board.setString("untouched", forType: .string))
      let changeCount = board.changeCount
      XCTAssertNotNil(library.finishPrompt(source, body: body, saveCopy: true, to: board))
      XCTAssertEqual(board.changeCount, changeCount)
      XCTAssertEqual(board.string(forType: .string), "untouched")
      XCTAssertEqual(try Data(contentsOf: url), before)
    }
  }
}
