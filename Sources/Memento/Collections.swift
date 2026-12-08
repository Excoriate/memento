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
        Button {
          library.creatingFolder = true
        } label: {
          Label("New Folder…", systemImage: "folder.badge.plus")
        }.buttonStyle(.plain).disabled(library.blocked)
        ForEach(library.folders, id: \.self) { path in
          let parts = path.split(separator: "/")
          filter(
            String(parts.last ?? ""), "folder.fill", library.folder == path, nil,
            tint: library.folderColor(path)
          ) {
            library.folder = library.folder == path ? nil : path
          }.padding(.leading, CGFloat(parts.count - 1) * 12).help(path)
            .contextMenu {
              Menu("Folder Color") {
                ForEach(LibraryColor.allCases, id: \.self) { shade in
                  Button {
                    library.setColor(shade, for: path)
                  } label: {
                    Label {
                      Text(shade.rawValue.capitalized + (library.colors[path] == shade ? " ✓" : ""))
                    } icon: {
                      Image(systemName: "circle.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(shade.color)
                    }
                  }
                }
                Divider()
                Button("Reset to Default") { library.setColor(nil, for: path) }
              }
              Button("Rename or Move Folder…") { rename(path, folder: true) }
              Button("Remove Folder…") {
                rename(path, folder: true)
                replacement = ""
              }
            }
        }
      }
      Section("Tags") {
        ForEach(library.tags, id: \.self) { tag in
          filter(
            tag, "number", library.selectedTags.contains(tag), nil,
            tint: LibraryColor.tag(tag).color
          ) {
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
              ? "Move “\(change.name)” and its contents to a folder path. Leave blank to remove the folder and move its snippets and subfolders to the top level. Matching paths merge."
              : "Rename “\(change.name)” everywhere. Enter another tag to merge them, or leave blank to remove this tag from all snippets."
          ).fixedSize(horizontal: false, vertical: true)
          TextField(change.folder ? "Folder path" : "Tag", text: $replacement).textFieldStyle(
            .roundedBorder)
          HStack {
            Spacer()
            Button("Cancel") { changing = nil }.keyboardShortcut(.cancelAction)
            let remove =
              change.folder
              ? Organization.folder(replacement) == nil
              : replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let removeTitle = change.folder ? "Remove Folder" : "Remove tag"
            Button(remove ? removeTitle : "Apply") {
              if change.folder {
                if library.moveFolder(change.name, to: replacement) { changing = nil }
              } else {
                let next = Organization.renameTag(change.name, to: replacement, in: library.items)
                if library.store(next) {
                  library.clearFilters()
                  changing = nil
                }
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
    _ title: String, _ symbol: String, _ selected: Bool, _ count: Int?, tint: Color = .secondary,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: symbol).foregroundStyle(
          tint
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

struct NewFolder: View {
  let library: Library
  @State private var name = ""
  @State private var shade = LibraryColor.orange
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("New Folder").font(.title2.bold())
      TextField("Folder name", text: $name)
        .textFieldStyle(.roundedBorder).focused($focused)
      Text("Use / for nested folders, such as Work/Reviews.")
        .foregroundStyle(.secondary)
      HStack(spacing: 9) {
        Text("Color").foregroundStyle(.secondary)
        ForEach(LibraryColor.allCases, id: \.self) { option in
          Button {
            shade = option
          } label: {
            Circle().fill(option.color).frame(width: 22, height: 22)
              .overlay {
                if option == shade {
                  Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                    .shadow(radius: 1)
                }
              }
          }.buttonStyle(.plain).help(option.rawValue.capitalized)
            .accessibilityLabel(option.rawValue.capitalized).accessibilityAddTraits(
              option == shade ? .isSelected : [])
        }
      }
      let path = Organization.folder(name)
      let exists = path.map { library.folders.contains($0) } ?? false
      if exists { Text("This folder already exists.") }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Create") {
          if let path, library.createFolder(path) {
            library.setColor(shade, for: path)
            dismiss()
          }
        }.keyboardShortcut(.defaultAction).disabled(path == nil || exists || library.blocked)
      }
    }.padding(24).frame(width: 380).onAppear { focused = true }
      .modifier(Errors(library: library))
  }
}
