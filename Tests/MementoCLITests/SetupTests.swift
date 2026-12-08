import XCTest

@testable import MementoCLI

final class SetupTests: XCTestCase {
  func testInvalidInstallTargetIsRejectedBeforeWriting() {
    XCTAssertThrowsError(try AgentSetup.run(["install", "unknown"]))
    XCTAssertThrowsError(try AgentSetup.run(["skill", "extra"]))
  }
}
