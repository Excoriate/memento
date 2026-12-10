import SwiftUI

struct SyntaxEditor: NSViewRepresentable {
  @Binding var text: String
  let syntax: Syntax
  var remix = false
  var insertion: Insertion?

  @MainActor final class Insertion {
    fileprivate weak var field: Field?
    func insert(_ marker: String) {
      guard let field else { return }
      field.window?.makeFirstResponder(field)
      field.insertPromptField(marker)
      field.scrollRangeToVisible(field.selectedRange())
    }
  }

  final class Field: NSTextView {
    var focusOnOpen = false
    var syntax: Syntax = .plain

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if focusOnOpen, let window {
        focusOnOpen = false
        window.makeFirstResponder(self)
      }
    }

    // Insert Field is available only in explicit forms. A fresh editor starts at
    // offset zero, inside the mode comment. Keep that line intact even on Select All.
    func insertPromptField(_ marker: String) {
      let source = string as NSString
      let header = source.lineRange(for: NSRange(location: 0, length: 0))
      let selection = selectedRange()
      if selection.location < NSMaxRange(header) || !string.contains(where: \.isNewline) {
        let separator = string.last?.isNewline == true ? "" : "\n"
        insertText(
          separator + marker, replacementRange: NSRange(location: source.length, length: 0))
      } else {
        insertText(marker, replacementRange: selection)
      }
    }

    // Temporary layout attributes leave undo, selection, clipboard and stored text untouched.
    func recolor() {
      guard !hasMarkedText(), let layoutManager else { return }
      layoutManager.removeTemporaryAttribute(
        .foregroundColor, forCharacterRange: NSRange(location: 0, length: string.utf16.count))
      for token in syntax.tokens(in: string) {
        layoutManager.addTemporaryAttribute(
          .foregroundColor, value: token.ink.color, forCharacterRange: token.range)
      }
    }
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>
    init(_ text: Binding<String>) { self.text = text }
    func textDidChange(_ notification: Notification) {
      guard let field = notification.object as? Field else { return }
      text.wrappedValue = field.string
      field.recolor()
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator($text) }

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    let field = Field(frame: scroll.contentView.bounds)
    field.isRichText = false
    field.importsGraphics = false
    field.allowsUndo = true
    field.isAutomaticQuoteSubstitutionEnabled = false
    field.isAutomaticDashSubstitutionEnabled = false
    field.isAutomaticTextReplacementEnabled = false
    field.isAutomaticSpellingCorrectionEnabled = false
    field.isContinuousSpellCheckingEnabled = false
    field.isAutomaticLinkDetectionEnabled = false
    field.drawsBackground = false
    field.font = .monospacedSystemFont(ofSize: remix ? 15 : NSFont.systemFontSize, weight: .regular)
    field.textColor = .textColor
    field.isVerticallyResizable = true
    field.isHorizontallyResizable = false
    field.autoresizingMask = [.width]
    field.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    field.textContainer?.containerSize = field.maxSize
    field.textContainer?.widthTracksTextView = true
    field.setAccessibilityLabel(remix ? "Remix text" : "Snippet text")
    field.focusOnOpen = remix
    field.delegate = context.coordinator
    insertion?.field = field
    scroll.documentView = field
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.text = $text
    guard let field = scroll.documentView as? Field, !field.hasMarkedText() else { return }
    let changed = !field.string.utf8.elementsEqual(text.utf8)
    guard changed || field.syntax != syntax else { return }
    if changed { field.string = text }
    field.syntax = syntax
    field.recolor()
  }
}
