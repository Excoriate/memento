import AppKit
import MementoCore
import SwiftUI

struct PromptFormView: View {
  let item: Snippet
  let form: PromptForm
  let finish: (String, Bool) -> String?
  let cancel: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var values: [String: String] = [:]
  @State private var lastField: String?
  @State private var focused: String?
  @State private var preview = false
  @State private var saveCopy = false
  @State private var error: String?

  private var progress: String {
    let required = form.fields.filter(\.required)
    let filled = required.filter {
      !values[$0.id, default: ""].allSatisfy(\.isWhitespace)
    }.count
    if required.isEmpty { return "All fields are optional" }
    return "Required fields · \(filled) of \(required.count) filled"
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Badge(item: item, size: 40)
        VStack(alignment: .leading, spacing: 3) {
          Text(item.displayTitle).font(.title2.bold()).lineLimit(1).help(item.displayTitle)
            .accessibilityAddTraits(.isHeader)
          Text(progress).foregroundStyle(.secondary).monospacedDigit()
        }
        Spacer()
        Button {
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { preview.toggle() }
        } label: {
          Label(preview ? "Edit Fields" : "Preview", systemImage: preview ? "pencil" : "eye")
        }.keyboardShortcut("p").help("Switch between fields and the exact text to copy (⌘P)")
      }.padding(20)
      Divider()
      if preview {
        ScrollView {
          Text(verbatim: form.render(values)).font(.body.monospaced()).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }.accessibilityLabel("Prompt preview").transition(.opacity)
      } else {
        fields.transition(.opacity)
      }
      Divider()
      VStack(alignment: .leading, spacing: 12) {
        if let error {
          Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.primary)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        if saveCopy {
          Label(
            "The new snippet includes your answers and may sync with your library.",
            systemImage: "icloud"
          ).font(.callout).foregroundStyle(.secondary)
        }
        HStack(spacing: 12) {
          Toggle("Save as new snippet", isOn: $saveCopy).toggleStyle(.checkbox)
            .help("Keep a separate filled copy in your library. The template stays unchanged.")
          Spacer()
          Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
          Button {
            error = finish(form.render(values), saveCopy)
          } label: {
            HStack(spacing: 10) {
              Text(saveCopy ? "Save & Copy" : "Copy Prompt")
              Text("⌘↩").accessibilityHidden(true)
            }
          }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
            .controlSize(.large).disabled(!form.isComplete(values))
        }
      }.padding(20)
    }
    .frame(minWidth: 510, idealWidth: 660, minHeight: 420, idealHeight: 580)
  }

  private var fields: some View {
    ScrollViewReader { reader in
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          ForEach(form.fields) { field in
            VStack(alignment: .leading, spacing: 6) {
              HStack(alignment: .firstTextBaseline) {
                Text(field.label).font(.headline)
                if !field.required { Text("Optional").font(.callout).foregroundStyle(.secondary) }
              }
              if !field.hint.isEmpty {
                Text(field.hint).foregroundStyle(.secondary).fixedSize(
                  horizontal: false, vertical: true)
              }
              AnswerEditor(
                text: Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 }),
                label: field.label + (field.required ? ", required" : ", optional"),
                hint: field.hint,
                initialFocus: field.id == (lastField ?? form.fields.first?.id)
              ) { active in
                if active {
                  lastField = field.id
                  focused = field.id
                  reader.scrollTo(field.id)
                } else if focused == field.id {
                  focused = nil
                }
              }
              .frame(height: 76)
              .background(
                Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8)
              )
              .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(
                  focused == field.id
                    ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.secondary.opacity(0.45),
                  lineWidth: focused == field.id ? 3 : 1
                )
                .allowsHitTesting(false)
              }
            }.id(field.id)
          }
          Text(
            "Tab moves between fields. Return adds a line. Leave optional fields blank to skip them."
          )
          .font(.callout).foregroundStyle(.secondary)
        }.padding(20)
      }
    }
  }
}

/// Keep multiline input literal, including quotes, dashes and pasted indentation.
private struct AnswerEditor: NSViewRepresentable {
  @Binding var text: String
  let label: String
  let hint: String
  let initialFocus: Bool
  let focusChanged: (Bool) -> Void

  final class Input: NSTextView {
    var focusOnOpen = false
    var focusChanged: (Bool) -> Void = { _ in }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if focusOnOpen, let window {
        focusOnOpen = false
        window.makeFirstResponder(self)
      }
    }

    override func becomeFirstResponder() -> Bool {
      guard super.becomeFirstResponder() else { return false }
      Task { @MainActor in
        if self.window?.firstResponder === self { self.focusChanged(true) }
      }
      return true
    }

    override func resignFirstResponder() -> Bool {
      guard super.resignFirstResponder() else { return false }
      Task { @MainActor in self.focusChanged(false) }
      return true
    }

    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>
    init(_ text: Binding<String>) { self.text = text }
    func textDidChange(_ notification: Notification) {
      guard let input = notification.object as? Input else { return }
      text.wrappedValue = input.string
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator($text) }

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    let input = Input(frame: scroll.contentView.bounds)
    input.isRichText = false
    input.importsGraphics = false
    input.allowsUndo = true
    input.isAutomaticQuoteSubstitutionEnabled = false
    input.isAutomaticDashSubstitutionEnabled = false
    input.isAutomaticTextReplacementEnabled = false
    input.isAutomaticSpellingCorrectionEnabled = false
    input.isContinuousSpellCheckingEnabled = false
    input.isAutomaticLinkDetectionEnabled = false
    input.drawsBackground = false
    input.font = .systemFont(ofSize: NSFont.systemFontSize)
    input.textColor = .textColor
    input.textContainerInset = NSSize(width: 6, height: 9)
    input.isVerticallyResizable = true
    input.isHorizontallyResizable = false
    input.autoresizingMask = [.width]
    input.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    input.textContainer?.containerSize = input.maxSize
    input.textContainer?.widthTracksTextView = true
    input.setAccessibilityLabel(label)
    input.setAccessibilityHelp(hint)
    input.string = text
    input.focusOnOpen = initialFocus
    input.focusChanged = focusChanged
    input.delegate = context.coordinator
    scroll.documentView = input
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.text = $text
    guard let input = scroll.documentView as? Input else { return }
    input.focusChanged = focusChanged
    if !input.hasMarkedText(), !input.string.utf8.elementsEqual(text.utf8) { input.string = text }
  }
}
