import MementoCore
import SwiftUI

@MainActor @Observable final class PickerState {
  var query = "" { didSet { if query != oldValue { selected = nil } } }
  var selected: UUID?
  func index(in rows: [Snippet]) -> Int? {
    guard !rows.isEmpty else { return nil }
    return rows.firstIndex { $0.id == selected } ?? 0
  }
  func move(_ step: Int, in rows: [Snippet]) {
    guard let i = index(in: rows) else { return }
    selected = rows[min(rows.count - 1, max(0, i + step))].id
  }
}

final class QuickPanel: NSPanel {
  private var origin: NSRunningApplication?
  override var canBecomeKey: Bool { true }

  // A click or a menu command can activate Memento even with a nonactivating panel.
  // Never steal focus if the user has switched to a third application.
  private func finish() {
    let previous = origin
    orderOut(nil)
    if NSApp.isActive, let previous, previous != .current, !previous.isTerminated {
      NSApp.yieldActivation(to: previous)
      previous.activate()
    }
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let key = event.charactersIgnoringModifiers, let digit = Int(key), (1...9).contains(digit),
      let field = initialFirstResponder as? SearchInput.Field, field.window === self,
      field.choose?(digit - 1) == true
    {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func resignKey() {
    super.resignKey()
    if isVisible { orderOut(nil) }
    origin = nil
  }
  init() {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 790, height: 462),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
      defer: false)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    isMovableByWindowBackground = true
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    level = .floating
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    title = "Quick Copy"
  }
  func toggle(_ library: Library) {
    if isVisible {
      finish()
      return
    }
    origin = NSWorkspace.shared.frontmostApplication
    contentView = NSHostingView(
      rootView: Palette(
        library: library, origin: origin, dismiss: { [weak self] in self?.finish() }
      )
      .ignoresSafeArea())
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
      ?? NSScreen.main
    {
      let bounds = screen.visibleFrame
      setFrameOrigin(
        NSPoint(
          x: bounds.midX - frame.width / 2, y: bounds.midY - frame.height / 2 + bounds.height * 0.07
        ))
    }
    makeKeyAndOrderFront(nil)
  }
}

private struct Palette: View {
  let library: Library
  let origin: NSRunningApplication?
  let dismiss: () -> Void
  @State private var picker = PickerState()
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var appeared = false
  @State private var failed = false
  @State private var remix: Snippet?
  @State private var values: [String: String] = [:]
  func copy(_ item: Snippet) {
    if library.use(item, origin: origin) { dismiss() } else { failed = true }
  }
  func command(_ selector: Selector) -> Bool {
    let rows = Search.results(library.items, query: picker.query)
    switch selector {
    case #selector(NSResponder.moveDown(_:)): picker.move(1, in: rows)
    case #selector(NSResponder.moveUp(_:)): picker.move(-1, in: rows)
    case #selector(NSResponder.insertTab(_:)):
      if let i = picker.index(in: rows) {
        let item = rows[i]
        if library.formIDs.contains(item.id) {
          copy(item)
        } else {
          var draft = item
          draft.body = PromptForm.settingMode(.automatic, in: item.body)
          remix = draft
        }
      }
    case #selector(NSResponder.insertNewline(_:)):
      if let i = picker.index(in: rows) { copy(rows[i]) } else { NSSound.beep() }
    case #selector(NSResponder.cancelOperation(_:)): dismiss()
    default: return false
    }
    return true
  }
  var body: some View {
    let rows = Search.results(library.items, query: picker.query)
    let current = picker.index(in: rows).map { rows[$0] }
    Group {
      if let original = remix {
        VStack(spacing: 0) {
          HStack {
            Badge(item: original)
            VStack(alignment: .leading, spacing: 3) {
              Text(original.displayTitle).font(.headline).lineLimit(1)
              Text("Remix · Edits apply to this copy only").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Back") {
              values = [:]
              remix = nil
              failed = false
            }.keyboardShortcut(.cancelAction)
          }.padding(16)
          Divider()
          let fields = PromptFields.names(in: original.body)
          if !fields.isEmpty {
            ScrollView {
              Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(fields, id: \.self) { name in
                  GridRow {
                    Text(name).lineLimit(1)
                    TextField(
                      "Value for this copy",
                      text: Binding(get: { values[name] ?? "" }, set: { values[name] = $0 })
                    ).textFieldStyle(.roundedBorder)
                  }
                }
              }
            }.frame(height: min(130, CGFloat(fields.count) * 32)).padding(14)
            Divider()
          }
          SyntaxEditor(
            text: Binding(get: { remix?.body ?? "" }, set: { remix?.body = $0 }),
            syntax: Syntax(fileExtension: original.fileExtension), remix: true
          ).padding(14)
          Divider()
          HStack {
            if failed { Text("Clipboard unavailable").foregroundStyle(.red) }
            Spacer()
            Button("Copy remix   ⌘↩") {
              guard var output = remix else { return }
              output.body = PromptFields.fill(output.body, with: values)
              if library.copy(output) { dismiss() } else { failed = true }
            }.keyboardShortcut(
              .return, modifiers: .command
            ).buttonStyle(.borderedProminent).disabled(original.body.isEmpty)
          }.padding(14)
        }
      } else {
        VStack(spacing: 0) {
          HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
            SearchInput(
              query: picker.query, changed: { picker.query = $0 }, command: command,
              choose: { index in
                let matches = Search.results(library.items, query: picker.query)
                guard matches.indices.contains(index) else { return false }
                copy(matches[index])
                return true
              }
            )
            .frame(height: 30)
            KeyCap(text: "esc").foregroundStyle(.secondary)
          }.padding(18)
          Divider()
          HStack(spacing: 0) {
            ScrollViewReader { proxy in
              ScrollView {
                LazyVStack(spacing: 3) {
                  ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    Button {
                      copy(item)
                    } label: {
                      HStack {
                        Row(
                          isForm: library.formIDs.contains(item.id), item: item, query: picker.query
                        )
                        if index < 9 { KeyCap(text: "⌘\(index+1)").foregroundStyle(.secondary) }
                      }.padding(.horizontal, 12).padding(.vertical, 4).background(
                        current?.id == item.id ? item.motif.color.opacity(0.19) : .clear,
                        in: RoundedRectangle(cornerRadius: 10)
                      )
                      .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(
                      current?.id == item.id ? .isSelected : []
                    ).id(item.id)
                  }
                }.padding(10)
              }.overlay {
                if rows.isEmpty {
                  ContentUnavailableView("No snippets found", systemImage: "magnifyingglass")
                }
              }
              .onChange(of: current?.id) { _, id in if let id { proxy.scrollTo(id) } }
            }.frame(width: current == nil ? nil : 345)
            if let current {
              Divider()
              ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                  Artwork(color: current.motif.color).frame(height: 54).clipShape(
                    RoundedRectangle(cornerRadius: 11)
                  ).accessibilityHidden(true)
                  Text(highlight(current.displayTitle, query: picker.query, fuzzy: true)).font(
                    .system(size: 22, weight: .bold, design: .rounded))
                  if let note = current.note {
                    SnippetNote(text: note, query: picker.query).lineLimit(3)
                  }
                  Text(Syntax.label(for: current.fileExtension)).font(.caption).foregroundStyle(
                    .secondary)
                  DiagramPreview(
                    sources: Diagram.sources(in: current.body, fileExtension: current.fileExtension)
                  )
                  Text(
                    Syntax(fileExtension: current.fileExtension).preview(
                      current.body, query: picker.query)
                  ).font(
                    .system(size: 13, design: .monospaced)
                  ).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
              }.id(current.id).transition(.opacity)
            }
          }.animation(reduced ? nil : .easeOut(duration: 0.12), value: current?.id)
          Divider()
          HStack(spacing: 7) {
            let isForm = current.map { library.formIDs.contains($0.id) } ?? false
            if failed {
              Text("Clipboard unavailable").foregroundStyle(.red)
            } else if let current {
              Text("\(current.body.count.formatted()) characters").foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if isForm, let current {
              Button("Copy Source") {
                if library.copy(current) { dismiss() } else { failed = true }
              }.keyboardShortcut(.return, modifiers: [.command, .shift])
            }
            KeyCap(text: "↑↓")
            Text("Select")
            if !isForm {
              Button {
                _ = command(#selector(NSResponder.insertTab(_:)))
              } label: {
                HStack {
                  KeyCap(text: "⇥")
                  Text("Remix")
                }
              }.buttonStyle(.plain).disabled(current == nil).help("Edit a one-time copy (Tab)")
            }
            KeyCap(text: "↩")
            Text(isForm ? "Fill Prompt" : "Copy")
          }.padding(.horizontal, 18).frame(height: 48)
        }
      }
    }.frame(width: 790, height: 462).background(
      .regularMaterial, in: RoundedRectangle(cornerRadius: 19)
    ).clipShape(RoundedRectangle(cornerRadius: 19)).overlay(
      RoundedRectangle(cornerRadius: 19).strokeBorder(.primary.opacity(0.13))
    )
    .scaleEffect(appeared || reduced ? 1 : 0.985).onAppear {
      withAnimation(reduced ? nil : .easeOut(duration: 0.13)) { appeared = true }
    }
  }
}

// Let the field editor handle composition, selection and ordinary editing shortcuts.
struct SearchInput: NSViewRepresentable {
  let query: String
  let changed: (String) -> Void
  let command: (Selector) -> Bool
  let choose: (Int) -> Bool
  var placeholder = "Search snippets, tags, notes, or text"
  var label = "Search snippets"
  var fontSize: CGFloat = 21
  final class Field: NSTextField {
    var choose: ((Int) -> Bool)?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      window?.initialFirstResponder = self
      window?.makeFirstResponder(self)
    }
  }
  final class Coordinator: NSObject, NSTextFieldDelegate {
    let input: SearchInput
    init(_ input: SearchInput) { self.input = input }
    func controlTextDidChange(_ obj: Notification) {
      if let field = obj.object as? NSTextField { input.changed(field.stringValue) }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
      guard !textView.hasMarkedText() else { return false }
      return input.command(selector)
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSTextField {
    let field = Field()
    field.stringValue = query
    field.choose = choose
    field.delegate = context.coordinator
    field.placeholderAttributedString = NSAttributedString(
      string: placeholder, attributes: [.foregroundColor: NSColor.secondaryLabelColor])
    field.setAccessibilityLabel(label)
    field.font = .systemFont(ofSize: fontSize)
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.usesSingleLineMode = true
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
  }
  func updateNSView(_ field: NSTextField, context: Context) {}
}
