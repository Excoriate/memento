import MementoCore
import SwiftUI

struct Errors: ViewModifier {
  let library: Library
  var active = true
  func body(content: Content) -> some View {
    content.alert(
      "Memento",
      isPresented: Binding(
        get: { active && library.error != nil }, set: { if !$0 { library.error = nil } })
    ) {
      Button("OK") { library.error = nil }
    } message: {
      Text(library.error ?? "")
    }
  }
}

struct Editor: View {
  let library: Library
  @State private var draft: Snippet
  @State private var tags: TagDraft
  @FocusState private var titleFocused: Bool
  @State private var discard = false
  @State private var showingDiagram = false
  init(library: Library, draft: Snippet) {
    self.library = library
    _draft = State(initialValue: draft)
    _tags = State(initialValue: TagDraft(draft.tags))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(library.items.contains(where: { $0.id == draft.id }) ? "Edit snippet" : "New snippet")
        .font(.title2.bold())
      HStack {
        Menu {
          ForEach(Snippet.Icon.allCases, id: \.self) { icon in
            Button {
              draft.icon = icon
            } label: {
              Label(icon.rawValue.capitalized, systemImage: icon.motif.symbol)
            }
          }
        } label: {
          Badge(item: draft)
        }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Snippet icon").help(
          "Choose an icon")
        TextField("Title", text: $draft.title).textFieldStyle(.plain).font(
          .title3.weight(.semibold)
        ).focused($titleFocused)
        if let ext = draft.fileExtension, !ext.isEmpty {
          Text("." + ext).foregroundStyle(.secondary).help("The format supplies this extension.")
        }
      }
      HStack {
        Image(systemName: "folder").foregroundStyle(.secondary).accessibilityHidden(true)
        TextField(
          "Folder, e.g. Engineering/Reviews",
          text: Binding(get: { draft.folder ?? "" }, set: { draft.folder = $0 }))
        Menu("Choose folder") {
          Button("Top level") { draft.folder = nil }
          ForEach(library.folders, id: \.self) { path in Button(path) { draft.folder = path } }
        }.fixedSize()
      }
      TagEntry(draft: $tags, choices: library.tags)
      Divider()
      HStack {
        Text("Snippet").font(.headline)
        Spacer()
        Text("Use {{?name}} for a field in Remix").font(.caption).foregroundStyle(.secondary)
      }
      HStack {
        Picker("Format", selection: $draft.fileExtension) {
          Text("Plain text").tag(String?.none)
          if let ext = library.editing?.fileExtension, !Syntax.pickerExtensions.contains(ext) {
            Text(Syntax.label(for: ext)).tag(Optional(ext))
          }
          Divider()
          ForEach(Syntax.pickerExtensions, id: \.self) { ext in
            Text(Syntax.label(for: ext)).tag(Optional(ext))
          }
        }.fixedSize().help("Choose syntax highlighting and the suggested export extension")
        Spacer()
        let diagrams = Diagram.sources(in: draft.body, fileExtension: draft.fileExtension)
        if !diagrams.isEmpty {
          Button {
            showingDiagram = true
          } label: {
            Label("Preview diagram", systemImage: "point.3.connected.trianglepath.dotted")
          }
          .popover(isPresented: $showingDiagram) {
            DiagramPreview(sources: diagrams).padding().frame(width: 580)
          }
        }
        if draft.body.utf8.count > Syntax.byteLimit
          && Syntax(fileExtension: draft.fileExtension) != .plain
        {
          Text("Highlighting paused above 64 KiB").font(.caption).foregroundStyle(.secondary)
        }
      }
      SyntaxEditor(text: $draft.body, syntax: Syntax(fileExtension: draft.fileExtension))
        .padding(10).background(
          .background, in: RoundedRectangle(cornerRadius: 10)
        ).overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary)).accessibilityLabel(
          "Snippet text")
      HStack(alignment: .firstTextBaseline) {
        Label("Note", systemImage: "note.text").foregroundStyle(.secondary)
        TextField(
          "Searchable context, excluded from copies",
          text: Binding(get: { draft.note ?? "" }, set: { draft.note = $0.isEmpty ? nil : $0 }),
          axis: .vertical
        ).lineLimit(1...3).accessibilityLabel("Note")
          .help(
            "Remember the source, model or reason for using this snippet. Library backups include notes."
          )
      }
      HStack {
        Toggle("Pinned", isOn: $draft.pinned)
        Spacer()
        Button("Cancel") {
          if !Library.identical(draft, library.editing)
            || tags != TagDraft(draft.tags)
          {
            discard = true
          } else {
            library.editing = nil
          }
        }.keyboardShortcut(.cancelAction)
        let conflict = library.draftConflict
        if conflict {
          Text("Changed or removed elsewhere. Save a separate copy to keep your draft.")
            .font(.callout).foregroundStyle(.secondary)
        }
        Button(conflict ? "Save as Copy" : "Save") {
          draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
          draft.tags = tags.saved
          draft.folder = Organization.folder(draft.folder ?? "")
          if conflict { library.saveDraftCopy(draft) } else { library.save(draft) }
        }.keyboardShortcut("s").buttonStyle(.borderedProminent)
          .disabled(
            draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || draft.body.isEmpty)
      }
    }.textFieldStyle(.roundedBorder).padding(24).frame(
      minWidth: 480, idealWidth: 560, minHeight: 460, idealHeight: 540
    )
    .onAppear { titleFocused = true }.interactiveDismissDisabled()
    .confirmationDialog("Discard changes?", isPresented: $discard) {
      Button("Discard changes", role: .destructive) { library.editing = nil }
      Button("Keep editing", role: .cancel) {}
    }
    .modifier(Errors(library: library))
  }
}
