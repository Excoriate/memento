import AppKit
import Carbon
import XCTest

@testable import Memento

@MainActor
final class ShortcutTests: XCTestCase {
  func testRecorderReservesEditingAndApplicationCommands() async throws {
    for code in [kVK_ANSI_V, kVK_ANSI_S, kVK_ANSI_Q, kVK_ANSI_C, kVK_ANSI_X, kVK_ANSI_Z] {
      for flags: NSEvent.ModifierFlags in [[], .shift, .command, [.command, .shift]] {
        XCTAssertNil(Shortcut.capture(try event(code, flags)))
      }
    }
  }

  func testRecorderAllowsDefaultAndAdditionalModifiers() async throws {
    XCTAssertEqual(Shortcut.capture(try event(kVK_Space, .option)), .standard)
    let chord = try XCTUnwrap(Shortcut.capture(try event(kVK_Space, [.control, .command, .shift])))
    XCTAssertEqual(chord.display, "⌃⇧⌘Space")
  }

  func testSavedCommandPasteIsRejectedBeforeCarbonRegistration() async throws {
    let data = Data(#"{"code":9,"modifiers":256,"key":"V"}"#.utf8)
    let saved = try JSONDecoder().decode(Shortcut.self, from: data)
    XCTAssertThrowsError(try HotKey().register(saved) {}) { error in
      XCTAssertEqual(error.localizedDescription, "Choose a shortcut with Control or Option.")
    }
  }

  private func event(_ code: Int, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
        windowNumber: 0, context: nil, characters: "v", charactersIgnoringModifiers: "v",
        isARepeat: false, keyCode: UInt16(code)))
  }
}
