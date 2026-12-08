import MementoCore
import SwiftUI
import XCTest

@testable import Memento

@MainActor
final class SyntaxTests: XCTestCase {
  func testLabelsAliasesAndExportKeepOriginalSuffix() async {
    for syntax in Syntax.allCases {
      for ext in syntax.extensions {
        XCTAssertEqual(Syntax(fileExtension: ext.uppercased()), syntax)
      }
    }
    XCTAssertEqual(Syntax(fileExtension: nil), .plain)
    XCTAssertEqual(Syntax(fileExtension: "unknown"), .plain)
    XCTAssertEqual(Syntax.label(for: "mJs"), "JavaScript (.mJs)")
    let item = Snippet(title: "demo", body: "const x = 1", fileExtension: "mJs")
    XCTAssertEqual(TextFile.suggestedFilename(for: item), "demo.mJs")
  }

  func testJavaScriptKeepsSearchAndExactUnicodeWhileIgnoringKeywordsInsideStrings() async {
    let source = "\u{feff}😀 e\u{301}\r\nconst x = \"// return\"; /* true */ run(42)\n"
    let tokens = Syntax.javascript.tokens(in: source)
    XCTAssertEqual(
      tokens.map { (source as NSString).substring(with: $0.range) },
      ["const", "\"// return\"", "/* true */", "run", "42"])
    XCTAssertEqual(tokens.map(\.ink), [.keyword, .string, .comment, .name, .number])
    let preview = Syntax.javascript.preview(source, query: "const")
    XCTAssertEqual(Array(String(preview.characters).utf8), Array(source.utf8))
    let matched = preview[preview.range(of: "const")!]
    XCTAssertNotNil(matched.foregroundColor)
    XCTAssertNotNil(matched.backgroundColor)
    XCTAssertNil(Syntax.plain.preview(source).foregroundColor)
  }

  func testMarkdownPreservesMarkupAndProtectsFencedCode() async {
    let source = "# Notes\n**bold** [link](https://example.org) `x`\n```js\n# inside\n```\n> quote"
    let preview = Syntax.markdown.preview(source)
    XCTAssertEqual(String(preview.characters), source)
    XCTAssertEqual(
      Syntax.markdown.tokens(in: source).map(\.ink),
      [.keyword, .keyword, .name, .string, .string, .comment])
    XCTAssertNotNil(preview[preview.range(of: "# Notes")!].foregroundColor)
  }

  func testExplicitFormatsAreSelectableWithoutDuplicateTags() async {
    let choices = Syntax.pickerExtensions
    XCTAssertEqual(Set(choices).count, choices.count)
    for ext in [
      "txt", "md", "tf", "tfvars", "hcl", "mmd", "mermaid", "js", "ts", "rs", "py", "json", "yaml",
    ] {
      XCTAssertTrue(choices.contains(ext), ext)
    }
    XCTAssertEqual(Syntax.label(for: "txt"), "Plain text (.txt)")
  }

  func testTerraformAliasesProtectURLsAndAllCommentStyles() async {
    let source =
      "resource \"example\" \"web\" {\n  url = \"https://site/#blue\" # comment\n  replicas = 2 // count\n  enabled = true /* false */\n}"
    for ext in ["tf", "TFVARS", "hcl"] {
      let syntax = Syntax(fileExtension: ext)
      XCTAssertEqual(syntax, .terraform)
      XCTAssertEqual(
        syntax.tokens(in: source).map(\.ink),
        [
          .keyword, .string, .string, .name, .string, .comment, .name, .number, .comment, .name,
          .keyword, .comment,
        ])
      XCTAssertEqual(String(syntax.preview(source).characters), source)
    }
  }

  func testMermaidAliasesHighlightArrowsOutsideLabelsAndComments() async {
    let source = "flowchart LR\r\n  A[\"%% -->\"] --> B -.-> C\r\n  %% graph TD"
    for ext in ["mmd", "MERMAID"] {
      let syntax = Syntax(fileExtension: ext)
      XCTAssertEqual(syntax, .mermaid)
      XCTAssertEqual(
        syntax.tokens(in: source).map(\.ink), [.keyword, .keyword, .string, .name, .name, .comment])
      XCTAssertEqual(Array(String(syntax.preview(source).characters).utf8), Array(source.utf8))
    }
  }

  func testEveryAdvertisedFormatAndSizeBoundary() async {
    let samples: [Syntax: String] = [
      .terraform: "resource", .mermaid: "flowchart LR",
      .markdown: "# Heading", .javascript: "const", .typescript: "interface", .c: "int",
      .cpp: "namespace", .css: "color: red", .go: "func", .html: "<p>", .java: "class",
      .json: "{\"key\":true}", .python: "def", .ruby: "require", .rust: "fn", .shell: "echo",
      .sql: "SELECT", .swift: "struct", .xml: "<doc/>", .yaml: "key: value",
    ]
    XCTAssertEqual(Set(samples.keys), Set(Syntax.allCases).subtracting([.plain]))
    for (syntax, sample) in samples {
      XCTAssertFalse(syntax.tokens(in: sample).isEmpty, syntax.rawValue)
    }
    let source = "let " + String(repeating: "x", count: Syntax.byteLimit - 4)
    XCTAssertEqual(Syntax.swift.tokens(in: source).count, 1)
    XCTAssertTrue(Syntax.swift.tokens(in: source + "x").isEmpty)
    XCTAssertEqual(String(Syntax.swift.preview(source + "x").characters), source + "x")
  }

  func testLiveEditAndFormatSwitchPreserveSelectionAndStorage() async throws {
    _ = NSApplication.shared
    var saved = ""
    let editor = SyntaxEditor(
      text: Binding(get: { saved }, set: { saved = $0 }), syntax: .javascript)
    let host = NSHostingView(rootView: editor)
    host.frame = NSRect(x: 0, y: 0, width: 400, height: 150)
    host.layoutSubtreeIfNeeded()
    func findField(_ view: NSView) -> SyntaxEditor.Field? {
      if let field = view as? SyntaxEditor.Field { return field }
      for child in view.subviews {
        if let field = findField(child) { return field }
      }
      return nil
    }
    let field = try XCTUnwrap(findField(host))
    XCTAssertGreaterThan(field.bounds.width, 0)
    XCTAssertTrue(field.allowsUndo)
    XCTAssertFalse(field.isAutomaticQuoteSubstitutionEnabled)
    XCTAssertFalse(field.isAutomaticDashSubstitutionEnabled)
    XCTAssertFalse(field.isRichText)
    let source = "const e = 'e\u{301}'\r\n"
    field.insertText(source, replacementRange: NSRange(location: 0, length: 0))
    XCTAssertEqual(Array(saved.utf8), Array(source.utf8))
    let layout = try XCTUnwrap(field.layoutManager)
    XCTAssertNotNil(
      layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil))
    let before = field.attributedString().copy() as! NSAttributedString
    let selection = NSRange(location: 1, length: 2)
    field.setSelectedRange(selection)
    host.rootView = SyntaxEditor(text: editor.$text, syntax: .plain)
    host.layoutSubtreeIfNeeded()
    XCTAssertNil(
      layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil))
    XCTAssertEqual(field.selectedRange(), selection)
    XCTAssertEqual(field.attributedString(), before)
    XCTAssertEqual(Array(field.string.utf8), Array(source.utf8))
  }
}
