import MementoCore
import SwiftUI

struct TagDraft: Equatable {
  private(set) var selected: [String]
  private(set) var pending = ""

  init(_ tags: [String]) {
    selected = Organization.uniqueTags(tags)
  }

  var saved: [String] { Organization.uniqueTags(selected + [pending]) }

  mutating func type(_ text: String) {
    guard let last = text.lastIndex(where: { $0 == "," || $0.isNewline }) else {
      pending = text
      return
    }
    let names = text[..<last].split { $0 == "," || $0.isNewline }.map(String.init)
    selected = Organization.uniqueTags(selected + names)
    pending = String(text[text.index(after: last)...])
  }

  mutating func commit() {
    selected = saved
    pending = ""
  }

  func contains(_ tag: String) -> Bool {
    let key = Organization.tagKey(tag)
    return selected.contains { Organization.tagKey($0) == key }
  }

  mutating func toggle(_ tag: String) {
    let key = Organization.tagKey(tag)
    if contains(tag) {
      selected.removeAll { Organization.tagKey($0) == key }
    } else {
      selected.append(tag)
      if key.hasPrefix(Organization.tagKey(pending)) { pending = "" }
    }
    if Organization.tagKey(pending) == key { pending = "" }
  }

  func suggestion(in tags: [String]) -> String? {
    let prefix = Organization.tagKey(pending)
    guard !prefix.isEmpty else { return nil }
    return tags.first { Organization.tagKey($0).hasPrefix(prefix) && !contains($0) }
  }

  mutating func complete(_ tag: String) {
    pending = tag
    commit()
  }
}

struct TagEntry: View {
  @Binding var draft: TagDraft
  let choices: [String]
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Image(systemName: "tag").foregroundStyle(.secondary).accessibilityHidden(true)
        TagInput(draft: $draft).frame(height: 24)
        if let match = draft.suggestion(in: choices) {
          Button {
            draft.complete(match)
          } label: {
            Label(match, systemImage: "plus").lineLimit(1).frame(maxWidth: 120)
          }.help("Complete tag with \(match)").accessibilityLabel("Add \(match)")
        }
        Menu("Choose tags") {
          ForEach(choices, id: \.self) { tag in
            Button {
              draft.toggle(tag)
            } label: {
              if draft.contains(tag) { Label(tag, systemImage: "checkmark") } else { Text(tag) }
            }
          }
        }.fixedSize().disabled(choices.isEmpty)
      }
      if !draft.selected.isEmpty {
        ScrollViewReader { proxy in
          ScrollView(.horizontal) { chips.padding(.vertical, 3) }
            .frame(height: 36)
            .onChange(of: draft.selected.last) { _, last in
              if let last { proxy.scrollTo(last, anchor: .trailing) }
            }
        }
      }
    }.animation(reduced ? nil : .smooth(duration: 0.16), value: draft.selected)
  }

  private var chips: some View {
    HStack(spacing: 6) {
      ForEach(draft.selected, id: \.self) { tag in
        Button {
          draft.toggle(tag)
        } label: {
          HStack(spacing: 5) {
            Text(tag).lineLimit(1)
            Image(systemName: "xmark").font(.caption2.bold())
          }.padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.purple.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }.buttonStyle(.plain).help("Remove \(tag)").accessibilityLabel("Remove tag \(tag)")
          .transition(.scale(scale: 0.92).combined(with: .opacity))
      }
    }
  }
}

// Consume Return in the field editor so repeated entries keep focus and IME composition stays native.
struct TagInput: NSViewRepresentable {
  @Binding var draft: TagDraft

  final class Coordinator: NSObject, NSTextFieldDelegate {
    @Binding var draft: TagDraft
    init(_ draft: Binding<TagDraft>) { _draft = draft }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField,
        let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText()
      else { return }
      draft.type(editor.string)
      if editor.string != draft.pending {
        editor.string = draft.pending
        editor.setSelectedRange(NSRange(location: draft.pending.utf16.count, length: 0))
      }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
      guard selector == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() else {
        return false
      }
      draft.type(textView.string)
      draft.commit()
      textView.string = ""
      return true
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator($draft) }

  func makeNSView(context: Context) -> NSTextField {
    let field = NSTextField()
    field.delegate = context.coordinator
    field.placeholderString = "Add tags with Return or a comma"
    field.setAccessibilityLabel("Tags")
    field.setAccessibilityHelp("Press Return or type a comma to add a tag.")
    field.isBezeled = true
    field.bezelStyle = .roundedBezel
    field.cell?.isScrollable = true
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
  }

  func updateNSView(_ field: NSTextField, context: Context) {
    if let editor = field.currentEditor() as? NSTextView {
      if !editor.hasMarkedText(), editor.string != draft.pending { editor.string = draft.pending }
    } else if field.stringValue != draft.pending {
      field.stringValue = draft.pending
    }
  }
}
