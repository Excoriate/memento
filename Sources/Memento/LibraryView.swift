import MementoCore
import SwiftUI

extension Snippet.Icon {
  var motif: (symbol: String, color: Color) {
    switch self {
    case .prompt: ("text.quote", .purple)
    case .review: ("arrow.triangle.pull", .orange)
    case .debug: ("ladybug.fill", .pink)
    case .terminal: ("terminal.fill", .teal)
    case .writing: ("pencil.line", .blue)
    case .code: ("chevron.left.forwardslash.chevron.right", .indigo)
    case .database: ("cylinder.split.1x2.fill", .cyan)
    case .test: ("checkmark.diamond.fill", .green)
    case .idea: ("lightbulb.fill", .yellow)
    case .docs: ("book.fill", .brown)
    }
  }
}
extension Snippet {
  var motif: (symbol: String, color: Color) {
    (icon ?? .prompt).motif
  }
}
struct Badge: View {
  let item: Snippet
  var size: CGFloat = 34
  var body: some View {
    Image(systemName: item.motif.symbol).font(.system(size: size * 0.46, weight: .medium))
      .foregroundStyle(item.motif.color).frame(width: size, height: size)
      .background(item.motif.color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.28))
      .accessibilityHidden(true)
  }
}

struct Row: View {
  var isForm = false
  let item: Snippet
  var query = ""
  var body: some View {
    HStack(spacing: 11) {
      Badge(item: item)
      VStack(alignment: .leading, spacing: 4) {
        Text(highlight(item.displayTitle, query: query, fuzzy: true)).font(.body.weight(.medium))
        Text(item.tags.isEmpty ? item.body : item.tags.joined(separator: "  ·  ")).font(.callout)
          .foregroundStyle(.secondary)
      }.lineLimit(1)
      Spacer(minLength: 0)
      if isForm {
        Image(systemName: "list.bullet.rectangle").foregroundStyle(.purple)
          .accessibilityLabel("Prompt form").help("Fill prompt")
      }
      if item.pinned {
        Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel(
          "Pinned")
      }
    }.padding(.vertical, 5).contentShape(Rectangle())
  }
}

struct SnippetNote: View {
  let text: String
  let query: String

  var body: some View {
    Label {
      Text(highlight(text, query: query)).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "note.text")
    }
    .font(.callout).foregroundStyle(.secondary)
    .accessibilityLabel("Note, " + text)
  }
}

struct LibraryView: View {
  @Bindable var library: Library
  let showPalette: () -> Void
  let showCommands: () -> Void
  let settings: () -> Void
  @State private var historyItem: Snippet?
  @FocusState private var searching: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    let rows = library.results
    let item = rows.first(where: { $0.id == library.selected }) ?? rows.first
    NavigationSplitView {
      Collections(library: library).navigationSplitViewColumnWidth(min: 165, ideal: 185, max: 275)
    } content: {
      VStack(spacing: 0) {
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Search snippets", text: $library.query).textFieldStyle(.plain).focused(
            $searching
          ).onSubmit { if let item { _ = library.use(item) } }
          if !library.query.isEmpty {
            Button {
              library.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain).accessibilityLabel("Clear search")
          }
        }.padding(9).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
          .padding(.horizontal, 14).padding(.top, 10)
        HStack {
          Text(library.folder ?? (library.pinnedOnly ? "Pinned" : "Snippets")).fontWeight(.semibold)
            .lineLimit(1)
          Spacer()
          Text(rows.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
            .contentTransition(.numericText()).animation(
              reduceMotion ? nil : .smooth(duration: 0.16), value: rows.count)
        }.padding(.horizontal, 19).padding(.top, 19).padding(.bottom, 5)
        List(selection: Binding(get: { item?.id }, set: { library.selected = $0 })) {
          ForEach(rows) { row in
            Row(isForm: library.formIDs.contains(row.id), item: row, query: library.query).tag(
              row.id
            ).contextMenu {
              Button(library.formIDs.contains(row.id) ? "Fill Prompt…" : "Copy") {
                _ = library.use(row)
              }
              Button("Copy Source") { _ = library.copy(row) }
              Button("Edit…") { library.edit(id: row.id) }
              Button(row.pinned ? "Unpin" : "Pin") { library.pin(row) }
              Divider()
              Button("Delete…", role: .destructive) { library.deleting = row }
            }
          }
        }.listStyle(.sidebar)
        Divider()
        HStack {
          Button(action: settings) { Image(systemName: "gearshape") }.help("Settings (⌘,)")
            .accessibilityLabel("Settings")
          Spacer()
          Button(action: showPalette) {
            HStack {
              Text("Quick Copy")
              if let shortcut = library.activeShortcut { KeyCap(text: shortcut.display) }
            }
          }.help("Open Quick Copy")
        }.buttonStyle(.plain).padding(15)
      }.navigationSplitViewColumnWidth(min: 245, ideal: 295, max: 390)
    } detail: {
      Group {
        if let item {
          Detail(item: item, library: library).id(item.id).transition(
            .asymmetric(insertion: .opacity.combined(with: .offset(y: 5)), removal: .opacity))
        } else if library.blocked {
          ContentUnavailableView(
            "Library unavailable", systemImage: "exclamationmark.triangle",
            description: Text("Check the library file and reopen Memento."))
        } else if let folder = library.folder, library.query.isEmpty, library.selectedTags.isEmpty,
          !library.pinnedOnly
        {
          ContentUnavailableView {
            Label {
              Text("Empty folder")
            } icon: {
              Image(systemName: "folder.fill").foregroundStyle(library.folderColor(folder))
            }
          } description: {
            Text("Create a snippet in “\(folder)” or import files with ⌘O.")
          } actions: {
            Button("New snippet") { library.newSnippet() }.buttonStyle(.borderedProminent)
          }
        } else if library.items.isEmpty {
          ContentUnavailableView {
            Label("Your first snippet", systemImage: "square.and.pencil")
          } description: {
            Text(
              "Save a prompt, Markdown, or code. Choose a format for syntax highlighting, or import files with ⌘O."
            )
          } actions: {
            Button("New snippet") { library.newSnippet() }.buttonStyle(.borderedProminent)
          }
        } else {
          ContentUnavailableView {
            Label("No matching snippets", systemImage: "magnifyingglass")
          } actions: {
            Button("Show all snippets") {
              library.clearFilters()
            }
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).animation(
        reduceMotion ? nil : .smooth(duration: 0.18), value: item?.id
      )
      .toolbar {
        ToolbarItemGroup {
          Button(action: showCommands) {
            Label("Command Palette…", systemImage: "command")
          }.help("Command Palette (⌘K)")
          Button {
            searching = true
          } label: {
            Label("Find", systemImage: "magnifyingglass")
          }.keyboardShortcut("f").help("Find (⌘F)")
          Button {
            library.newPrompt()
          } label: {
            Label("New Prompt Form", systemImage: "list.bullet.rectangle.portrait")
          }.disabled(library.blocked).help("New prompt form (⌥⌘N)")
          Button {
            library.newSnippet()
          } label: {
            Label("New snippet", systemImage: "plus")
          }.disabled(library.blocked).help("New snippet (⌘N)")
        }
        if let item {
          ToolbarItemGroup {
            DirectShortcutButton(shortcuts: library.directShortcuts, id: item.id).id(item.id)
            Button {
              library.pin(item)
            } label: {
              Label(item.pinned ? "Unpin" : "Pin", systemImage: item.pinned ? "pin.fill" : "pin")
            }.help(item.pinned ? "Unpin" : "Pin")
            Button {
              library.edit(id: item.id)
            } label: {
              Label("Edit", systemImage: "square.and.pencil")
            }.keyboardShortcut("e").help("Edit (⌘E)")
            Menu {
              Button("Copy Source") { _ = library.copy(item) }
              Button("Export Snippet…") { library.exportText(item) }
              Button {
                historyItem = item
              } label: {
                Label("Version History…", systemImage: "clock.arrow.circlepath")
              }
              Button("Duplicate…") {
                library.editing = Snippet(
                  title: item.title + " copy", body: item.body, tags: item.tags, icon: item.icon,
                  folder: item.folder, fileExtension: item.fileExtension, note: item.note)
              }
              Divider()
              Button("Delete…", role: .destructive) { library.deleting = item }
            } label: {
              Label("More", systemImage: "ellipsis.circle")
            }
          }
        }
      }
    }
    .sheet(isPresented: $library.creatingFolder) { NewFolder(library: library) }
    .sheet(item: $historyItem) { item in History(library: library, id: item.id) }
    .sheet(item: $library.editing) { draft in Editor(library: library, draft: draft) }
    .alert(
      "Delete snippet?",
      isPresented: Binding(
        get: { library.deleting != nil }, set: { if !$0 { library.deleting = nil } }),
      presenting: library.deleting
    ) { target in
      Button("Delete", role: .destructive) {
        library.deleteIfUnchanged(target)
      }
      Button("Cancel", role: .cancel) {}
    } message: { target in
      Text("“\(target.displayTitle)” will be removed from this Mac.")
    }
    .modifier(
      Errors(
        library: library,
        active: !library.creatingFolder && library.editing == nil && historyItem == nil))
  }
}

struct KeyCap: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: 12, weight: .medium)).padding(.horizontal, 6).padding(
      .vertical, 3
    ).background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
  }
}

private struct Detail: View {
  let item: Snippet
  let library: Library
  @Environment(\.accessibilityReduceMotion) var reduced
  private var isForm: Bool { library.formIDs.contains(item.id) }
  private var confirmed: Bool {
    library.copied == item && library.copied?.body.utf8.elementsEqual(item.body.utf8) == true
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          ZStack(alignment: .bottomLeading) {
            Artwork(color: item.motif.color).frame(height: 105).clipShape(
              RoundedRectangle(cornerRadius: 16))
            Image(systemName: item.motif.symbol).font(.system(size: 27, weight: .medium))
              .foregroundStyle(.white).frame(width: 54, height: 54).background(
                .black.opacity(0.34), in: RoundedRectangle(cornerRadius: 15)
              ).padding(18)
          }.accessibilityHidden(true)
          Text(item.displayTitle).font(.system(size: 30, weight: .bold, design: .rounded))
            .textSelection(
              .enabled
            ).fixedSize(horizontal: false, vertical: true)
          if isForm {
            Label(
              "Prompt form · Fill in the fields to make a one-time copy",
              systemImage: "list.bullet.rectangle"
            )
            .font(.callout.weight(.medium)).foregroundStyle(.purple)
          }
          if !item.tags.isEmpty {
            ScrollView(.horizontal) {
              HStack {
                ForEach(item.tags, id: \.self) { tag in
                  Button {
                    library.clearFilters()
                    library.selectedTags = [
                      library.tags.first { Organization.tagKey($0) == Organization.tagKey(tag) }
                        ?? tag
                    ]
                  } label: {
                    TagChip(name: tag)
                  }.buttonStyle(.plain).help("Filter by \(tag)")
                }
              }
            }.scrollIndicators(.hidden)
          }
          if let note = item.note {
            SnippetNote(text: note, query: library.query).textSelection(.enabled)
          }
          Divider()
          Label(Syntax.label(for: item.fileExtension), systemImage: "doc.text").font(.callout)
            .foregroundStyle(.secondary)
          DiagramPreview(sources: Diagram.sources(in: item.body, fileExtension: item.fileExtension))
          Text(Syntax(fileExtension: item.fileExtension).preview(item.body, query: library.query))
            .font(
              .system(size: 15, design: .monospaced)
            ).lineSpacing(6)
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).fixedSize(
              horizontal: false, vertical: true)
        }.padding(30)
      }
      Divider()
      HStack {
        if let folder = item.folder {
          Label {
            Text(folder)
          } icon: {
            Image(systemName: "folder.fill").foregroundStyle(library.folderColor(folder))
          }.lineLimit(1).help(folder)
        } else {
          Text("\(item.body.count.formatted()) characters")
        }
        Spacer()
        Button {
          _ = library.use(item)
        } label: {
          Label(
            confirmed ? "Copied" : isForm ? "Fill Prompt…" : "Copy snippet",
            systemImage: confirmed ? "checkmark" : isForm ? "list.bullet.rectangle" : "doc.on.doc"
          ).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(
          .return, modifiers: .command
        ).help(isForm ? "Fill prompt (⌘Return)" : "Copy snippet (⌘Return)")
        .animation(reduced ? nil : .snappy, value: confirmed)

      }.padding(.horizontal, 28).padding(.vertical, 15)
    }
  }
}

// Offset sheets echo the stack on the app icon.
struct Artwork: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var unfolded = false
  let color: Color
  var body: some View {
    GeometryReader { geo in
      ZStack {
        LinearGradient(
          colors: [color, color.opacity(0.74), .black.opacity(0.55)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
        ForEach(0..<9, id: \.self) { i in
          RoundedRectangle(cornerRadius: 26).fill(
            LinearGradient(
              colors: [.white.opacity(0.75), color, .black.opacity(0.85)], startPoint: .topLeading,
              endPoint: .bottomTrailing)
          )
          .overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.42), lineWidth: 1))
          .shadow(color: .black.opacity(0.27), radius: 9, x: -4, y: 3)
          .frame(width: geo.size.width * 0.68, height: 260)
          .rotationEffect(.degrees(Double(i) * (unfolded || reduced ? 8 : 4) - 42))
          .position(
            x: geo.size.width * (0.62 + CGFloat(i) * 0.065),
            y: geo.size.height + 53 - CGFloat(i) * 9)
        }
      }.background(color).onAppear {
        withAnimation(reduced ? nil : .spring(duration: 0.46, bounce: 0.12)) { unfolded = true }
      }
    }
  }
}
