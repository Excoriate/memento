import Foundation
import MementoCore
import XCTest

final class PromptFormTests: XCTestCase {
  private func parse(_ body: String, ext: String? = "md") -> PromptForm? {
    PromptForm(snippet: Snippet(title: "Example", body: body, fileExtension: ext))
  }

  private func explicit(_ body: String) throws -> PromptForm {
    try XCTUnwrap(parse(PromptForm.settingMode(.form, in: body), ext: nil))
  }

  func testAutomaticBriefKeepsInstructionsAndOnlyRequiresFirstAnswer() throws {
    let source = """
      # Goal

      [What is needed?]

      ## Context

      [Supply details.]

      ## Checks

      [Add a test.]

      Always report failures, including {{?literal}}.

      ## Defaults
      ### Limits
      Keep this.
      """
    let form = try XCTUnwrap(parse(source, ext: "MARKDOWN"))
    XCTAssertEqual(form.fields.map(\.label), ["Goal", "Context", "Checks"])
    XCTAssertEqual(form.fields.map(\.hint), ["What is needed?", "Supply details.", "Add a test."])
    XCTAssertEqual(form.fields.map(\.required), [true, false, false])
    let answers = [form.fields[0].id: "Fix it.", form.fields[1].id: " \n"]
    XCTAssertTrue(form.isComplete(answers))
    XCTAssertFalse(form.isComplete([form.fields[1].id: "Context only"]))
    XCTAssertEqual(
      form.render(answers),
      """
      # Goal

      Fix it.

      ## Checks

      Always report failures, including {{?literal}}.

      ## Defaults
      ### Limits
      Keep this.
      """)
    XCTAssertNil(parse(source, ext: "swift"))
    XCTAssertNil(parse(PromptForm.settingMode(.plain, in: source)))
  }

  func testOrdinaryMarkdownAndLegacyRemixStayLiteral() {
    for source in [
      "{{?name}}", "# Task\n[One hint]", "# A\n[One hint]\n# A\n[Other hint]",
      "# A\n[One hint](url)\n# B\n[Other hint][link]",
      "# A\n[Read me]\n# B\n[More info]\n\n[READ   ME]: /a\n[more info]: /b",
      "# A\n[[Wiki link]]\n# B\n[x]", "# A\nNarrative\n[Later text]\n# B\n[More text]",
      "~~~md\n# A\n[One hint]\n# B\n[Other hint]\n~~~",
      "# A\n    [One hint]\n# B\n    [Other hint]",
    ] { XCTAssertNil(parse(source), source) }
  }

  func testDirectiveAllowsOneShortHintAndRoundTripsSourceBytes() throws {
    for ending in ["\n", "\r\n", "\r"] {
      let body = "# Goal" + ending + "[Task]" + ending + "e\u{301}  \n"
      let marked = PromptForm.settingMode(.form, in: body)
      XCTAssertTrue(marked.hasPrefix(PromptForm.formDirective + ending))
      XCTAssertEqual(PromptForm.mode(in: marked), .form)
      let form = try XCTUnwrap(parse(marked))
      let answer = "  🧑🏻‍💻\r\n\t$1\\ "
      XCTAssertEqual(
        Array(form.render([form.fields[0].id: answer]).utf8),
        Array(body.replacingOccurrences(of: "[Task]", with: answer).utf8))
      let plain = PromptForm.settingMode(.plain, in: marked)
      XCTAssertNil(parse(plain))
      XCTAssertEqual(Array(PromptForm.settingMode(.automatic, in: plain).utf8), Array(body.utf8))
      XCTAssertEqual(PromptForm.settingMode(.form, in: marked), marked)
    }
  }

  func testRepeatedNamesUseOneAnswerWithoutRecursiveExpansion() throws {
    let form = try explicit("{{?Name|optional}} / {{? Name }} / {{?Other}} / {{?Extra|optional}}!")
    XCTAssertEqual(form.fields.map(\.id), ["Name", "Other", "Extra"])
    XCTAssertEqual(form.fields.map(\.required), [true, true, false])
    XCTAssertFalse(form.isComplete(["Name": "\t\n", "Other": "x"]))
    XCTAssertEqual(form.render(["Other": "x"]), " /  / x / !")
    let answers = ["Name": "{{?Other}}", "Other": "value"]
    XCTAssertTrue(form.isComplete(answers))
    XCTAssertEqual(form.render(answers), "{{?Other}} / {{?Other}} / value / !")
  }

  func testLiteralFencesAndMalformedTokensSurvive() throws {
    let literal = """
      ````md
      ```
      # Example
      [Ignore this]
      {{?ignore}}
      `````
        ~~~
      ~~~text
      {{?ignore}}
      ~~~
          {{?ignore}}
      {{?}} {{?  }} {{?bad|typo}} {{ordinary}}
      ```
      {{?unclosed}}
      """
    let form = try explicit("{{?real}}\n" + literal)
    XCTAssertEqual(form.fields.map(\.id), ["real"])
    XCTAssertEqual(form.render(["real": "yes"]), "yes\n" + literal)
  }

  func testOmittingLastSectionPreservesAnswerWhitespaceAndSourceEnding() throws {
    let source = "# Goal\n\n{{?goal}}\n\n## Extra\n\n{{?extra|optional}}"
    for ending in ["", "\n"] {
      let form = try explicit(source + ending)
      XCTAssertEqual(form.render(["goal": "keep  \n"]), "# Goal\n\nkeep  \n" + ending)
    }
    XCTAssertEqual(try explicit(source).render(["goal": "keep\r"]), "# Goal\n\nkeep\r")
    let fixed = try explicit("# Parent\n{{?extra|optional}}\n## Fixed heading")
    XCTAssertEqual(fixed.render([:]), "# Parent\n## Fixed heading")
  }

  func testHeadingAnswersSurviveEmptyBodiesAndBlankTitlesLeaveTheirProse() throws {
    let form = try explicit("# {{?Goal}}\n{{?Details|optional}}\n# Instructions\nAlways check.")
    let answers = ["Goal": "Ship the fix"]
    XCTAssertTrue(form.isComplete(answers))
    XCTAssertEqual(form.render(answers), "# Ship the fix\n# Instructions\nAlways check.")

    let optional = try explicit("# Parent\n## {{?Title|optional}}\nKeep this.")
    XCTAssertEqual(optional.render([:]), "# Parent\nKeep this.")
    XCTAssertEqual(optional.render(["Title": "#"]), "# Parent\n## #\nKeep this.")
    let empty = try explicit("# Parent\n  ## {{?Title|optional}} ##")
    XCTAssertEqual(empty.render([:]), "")
    XCTAssertFalse(empty.isComplete([:]))
  }

  func testEmptySubtreesDisappearButFilledDescendantsKeepParents() throws {
    let form = try explicit(
      "# Parent\n## Child\n{{?one|optional}}\n## Other\n{{?two|optional}}\n# End\nKeep")
    XCTAssertEqual(form.render([:]), "# End\nKeep")
    XCTAssertEqual(form.render(["two": "yes"]), "# Parent\n## Other\nyes\n# End\nKeep")
    let optional = try explicit("{{?one|optional}}")
    XCTAssertFalse(optional.isComplete([:]))
    XCTAssertTrue(optional.isComplete(["one": "ok"]))
  }
}
