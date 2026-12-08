import MementoCore
import SwiftUI

struct Collections: View {
  @Bindable var library: Library
  @State private var changing: Rename?
  @State private var replacement = ""
  private struct Rename: Identifiable {
    let name: String
    let folder: Bool
    var id: String { name }
  }
  var body: some View {
    List {
      Section("Library") {
        filter(
          "All snippets", "square.stack",
          library.folder == nil && !library.pinnedOnly && library.selectedTags.isEmpty,
          library.items.count
        ) {
          library.clearFilters()
        }
        filter("Pinned", "pin", library.pinnedOnly, library.items.filter(\.pinned).count) {
          library.pinnedOnly.toggle()
        }
      }
      Section("Folders") {
        ForEach(library.folders, id: \.self) { path in
          let parts = path.split(separator: "/")
          filter(String(parts.last ?? ""), "folder.fill", library.folder == path, nil) {
            library.folder = library.folder == path ? nil : path
          }.padding(.leading, CGFloat(parts.count - 1) * 12).help(path)
            .contextMenu { Button("Rename or move folder…") { rename(path, folder: true) } }
        }
        Button {
          library.newSnippet()
        } label: {
          Label("New in folder…", systemImage: "folder.badge.plus")
        }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(library.blocked).help(
          "Create a folder by saving a snippet in it")
      }
      Section("Tags") {
        ForEach(library.tags, id: \.self) { tag in
          filter(tag, "number", library.selectedTags.contains(tag), nil) {
            if !library.selectedTags.insert(tag).inserted { library.selectedTags.remove(tag) }
          }.help("Match all selected tags").contextMenu {
            Button("Rename, merge or remove tag…") { rename(tag, folder: false) }
          }
        }
      }
    }.listStyle(.sidebar)
      .sheet(item: $changing) { change in
        VStack(alignment: .leading, spacing: 16) {
          Text(change.folder ? "Move or rename folder" : "Manage tag").font(.title2.bold())
          Text(
            change.folder
              ? "Move “\(change.name)” and its contents to a folder path. Leave blank to move its contents to the top level."
              : "Rename “\(change.name)” everywhere. Enter another tag to merge them, or leave blank to remove this tag from all snippets."
          ).fixedSize(horizontal: false, vertical: true)
          TextField(change.folder ? "Folder path" : "Tag", text: $replacement).textFieldStyle(
            .roundedBorder)
          HStack {
            Spacer()
            Button("Cancel") { changing = nil }.keyboardShortcut(.cancelAction)
            Button(
              replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !change.folder
                ? "Remove tag" : "Apply"
            ) {
              let next =
                change.folder
                ? Organization.moveFolder(change.name, to: replacement, in: library.items)
                : Organization.renameTag(change.name, to: replacement, in: library.items)
              if library.store(next) {
                library.clearFilters()
                changing = nil
              }
            }.keyboardShortcut(.defaultAction).disabled(!change.folder && replacement.contains(","))
          }
        }.padding(24).frame(width: 390).modifier(Errors(library: library))
      }
  }
  private func rename(_ name: String, folder: Bool) {
    replacement = name
    changing = Rename(name: name, folder: folder)
  }
  private func filter(
    _ title: String, _ symbol: String, _ selected: Bool, _ count: Int?, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: symbol).foregroundStyle(
          symbol == "folder.fill" ? Color.orange : Color.secondary
        ).frame(width: 18)
        Text(title).lineLimit(1)
        Spacer(minLength: 2)
        if let count { Text(count.formatted()).foregroundStyle(.secondary).monospacedDigit() }
        if selected {
          Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color.accentColor)
        }
      }.padding(.vertical, 5).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }
}
