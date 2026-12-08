import SwiftUI
import XCTest

@testable import Memento

final class TagEntryTests: XCTestCase {
  func testReturnAndSaveAgreeWithoutChangingTheOriginal() {
    let original = TagDraft(["Swift", "one, existing tag"])
    var edit = original
    edit.type("  Code Review ")
    XCTAssertNotEqual(edit, original)
    let saved = edit.saved
    XCTAssertEqual(saved, ["Swift", "one, existing tag", "Code Review"])
    edit.commit()
    XCTAssertEqual(edit.selected, saved)
    XCTAssertEqual(edit.pending, "")
    edit.type("SWIFT")
    edit.commit()
    edit.commit()
    XCTAssertEqual(edit.selected, saved)
    edit.toggle("code review")
    XCTAssertEqual(edit, original)
  }

  func testPasteCommitsDelimitedNamesAndKeepsTheLastEditable() {
    var edit = TagDraft([])
    edit.type("Swift, swift , ,C++\r\nRésumé\nNext tag")
    XCTAssertEqual(edit.selected, ["Swift", "C++", "Résumé"])
    XCTAssertEqual(edit.pending, "Next tag")
    edit.type("Next tag,")
    XCTAssertEqual(edit.pending, "")
    XCTAssertEqual(edit.selected.last, "Next tag")
  }

  func testSuggestionReplacesPrefixButMenuKeepsUnrelatedTyping() {
    var edit = TagDraft(["Review"])
    edit.type("re")
    XCTAssertEqual(edit.suggestion(in: ["Review", "Research"]), "Research")
    edit.complete("Research")
    XCTAssertEqual(edit.pending, "")
    edit.type("RevI")
    edit.toggle("Revision")
    XCTAssertEqual(edit.saved, ["Review", "Research", "Revision"])
    edit.toggle("Revision")
    edit.type("draft")
    edit.toggle("Swift")
    XCTAssertEqual(edit.saved, ["Review", "Research", "Swift", "draft"])
  }

  @MainActor
  func testFieldConsumesReturnAndLeavesTabToAppKit() {
    var draft = TagDraft([])
    let delegate = TagInput.Coordinator(.init(get: { draft }, set: { draft = $0 }))
    let field = NSTextField()
    let editor = NSTextView()
    editor.string = "Two words"
    XCTAssertTrue(
      delegate.control(
        field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    XCTAssertEqual(draft.selected, ["Two words"])
    XCTAssertEqual(editor.string, "")
    XCTAssertFalse(
      delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
  }

  @MainActor
  func testRepeatedReturnInNativeFieldKeepsFocusAndUpdatesPendingSave() throws {
    var draft = TagDraft([])
    let host = NSHostingView(
      rootView: TagEntry(draft: .init(get: { draft }, set: { draft = $0 }), choices: []))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 440, height: 140), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    func field(in view: NSView) -> NSTextField? {
      if let input = view as? NSTextField, input.isEditable { return input }
      for child in view.subviews {
        if let input = field(in: child) { return input }
      }
      return nil
    }
    let input = try XCTUnwrap(field(in: host))
    XCTAssertTrue(window.makeFirstResponder(input))
    let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
    for tag in ["Two words", "Swift"] {
      editor.insertText(tag, replacementRange: editor.selectedRange())
      editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      XCTAssertTrue(window.firstResponder === editor)
      XCTAssertEqual(editor.string, "")
    }
    editor.insertText("Tools, Last", replacementRange: editor.selectedRange())
    XCTAssertEqual(draft.selected, ["Two words", "Swift", "Tools"])
    editor.insertText(" one", replacementRange: editor.selectedRange())
    XCTAssertEqual(draft.saved, ["Two words", "Swift", "Tools", "Last one"])
  }

  @MainActor
  func testManyTagsLeaveRoomForSnippetText() {
    func height(_ count: Int) -> CGFloat {
      let tags = (0..<count).map { "Example tag number \($0)" }
      let host = NSHostingController(
        rootView: TagEntry(draft: .constant(TagDraft(tags)), choices: []))
      return host.sizeThatFits(in: CGSize(width: 432, height: 460)).height
    }
    XCTAssertGreaterThan(height(1), height(0))
    XCTAssertEqual(height(30), height(1))
    XCTAssertLessThan(height(30), 120)
  }
}
