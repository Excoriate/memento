import XCTest

@testable import Memento

final class PromptFieldTests: XCTestCase {
  func testExplicitFieldsRepeatWithoutRecursingOrRewritingCode() {
    let text = "{{name}} \u{7B}x:1} {{?branch}} {{?risk area}}\n{{?branch}} {{?missing}}"
    XCTAssertEqual(PromptFields.names(in: text), ["branch", "risk area", "missing"])
    XCTAssertEqual(
      PromptFields.fill(text, with: ["branch": "{{?risk area}}", "risk area": "$1\\test"]),
      "{{name}} {x:1} {{?risk area}} $1\\test\n{{?risk area}} {{?missing}}")
  }
}
