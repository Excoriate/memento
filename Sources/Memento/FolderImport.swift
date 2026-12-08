import MementoCore
import SwiftUI

enum FolderImport {
  struct File: Identifiable, Sendable {
    let id: String
    let snippet: Snippet
  }

  static func files(in directory: URL) throws -> [File] {
    let extensions = Set(Syntax.allCases.flatMap(\.extensions))
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
    let urls = try FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    var files: [File] = []
    var remaining = 32 * 1024 * 1024
    for url in urls.sorted(by: {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }) {
      try Task.checkCancellation()
      guard extensions.contains(url.pathExtension.lowercased()),
        let info = try? url.resourceValues(forKeys: keys),
        info.isRegularFile == true, info.isSymbolicLink == false,
        let size = info.fileSize, size > 0, size <= 2 * 1024 * 1024,
        var snippet = try? TextFile.readForFolderImport(url, limit: 2 * 1024 * 1024),
        !snippet.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { continue }
      remaining -= snippet.body.utf8.count
      guard remaining >= 0 else { throw CocoaError(.fileReadTooLarge) }
      if snippet.icon == .docs {
        snippet.title = snippet.title.replacingOccurrences(of: "-", with: " ").replacingOccurrences(
          of: "_", with: " ")
        snippet.title = snippet.title.prefix(1).uppercased() + snippet.title.dropFirst()
      }
      files.append(File(id: url.lastPathComponent, snippet: snippet))
    }
    return files
  }

  static func additions(_ files: [File], folder: String, tags: [String], existing: [Snippet])
    -> [Snippet]
  {
    let path = Organization.folder(folder)
    var seen = Set(existing.filter { $0.folder == path }.map { Data($0.body.utf8) })
    return files.compactMap { file in
      guard seen.insert(Data(file.snippet.body.utf8)).inserted else { return nil }
      var item = file.snippet.identified(by: UUID())
      item.folder = path
      item.tags = Organization.uniqueTags(tags)
      return item
    }
  }
}

struct FolderImportView: View {
  let library: Library
  let directory: URL
  @Environment(\.dismiss) private var dismiss
  @State private var folder = ""
  @State private var tags = TagDraft([])
  @State private var files: [FolderImport.File]?
  @State private var selected = Set<String>()
  @State private var failure: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("Import Folder", systemImage: "folder.badge.plus").font(.title2.bold())
      Text(directory.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
      TextField("Destination folder", text: $folder).accessibilityLabel("Destination folder")
      TagEntry(draft: $tags, choices: library.tags)
      if let files {
        if files.isEmpty {
          ContentUnavailableView("No supported files", systemImage: "doc")
        } else {
          HStack {
            Text("\(selected.count) of \(files.count) selected").font(.headline)
            Spacer()
            Button("All") { selected = Set(files.map(\.id)) }
            Button("None") { selected.removeAll() }
          }
          List(files) { file in
            Toggle(
              file.id,
              isOn: Binding(
                get: { selected.contains(file.id) },
                set: { on in
                  if on { selected.insert(file.id) } else { selected.remove(file.id) }
                })
            ).toggleStyle(.checkbox)
          }.clipShape(RoundedRectangle(cornerRadius: 9))
        }
      } else if failure == nil {
        ProgressView()
      }
      Text(
        "Shows supported UTF-8 files up to 2 MiB each, 32 MiB total, in this folder only. Identical text in the destination is skipped. Your originals stay in place."
      )
      .font(.caption).foregroundStyle(.secondary)
      Text("If GitHub sync is connected, imported snippets will sync to that repository.").font(
        .caption
      ).foregroundStyle(.secondary)
      if let failure { Text(failure).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Import") { save() }.keyboardShortcut(.defaultAction)
          .disabled(selected.isEmpty || Organization.folder(folder) == nil || library.blocked)
      }
    }.padding(22).frame(width: 520, height: 540)
      .task {
        folder = library.folder ?? directory.lastPathComponent
        do {
          let directory = directory
          let loaded = try await Task.detached(priority: .userInitiated) {
            try FolderImport.files(in: directory)
          }.value
          files = loaded
          selected = Set(loaded.filter { !$0.id.lowercased().hasPrefix("readme.") }.map(\.id))
        } catch { failure = error.localizedDescription }
      }
  }

  private func save() {
    guard let path = Organization.folder(folder) else { return }
    let additions = FolderImport.additions(
      (files ?? []).filter { selected.contains($0.id) }, folder: path, tags: tags.saved,
      existing: library.items)
    guard let first = additions.first else {
      failure = "All selected text is already in this folder."
      return
    }
    guard library.store(additions + library.items, folders: library.savedFolders + [path]) else {
      failure = library.error
      return
    }
    library.clearFilters()
    library.folder = path
    library.selected = first.id
    dismiss()
  }
}
