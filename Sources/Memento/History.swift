import MementoCore
import SwiftUI

extension Library {
  func restore(_ revisionID: UUID, for id: UUID) -> Bool {
    guard var item = items.first(where: { $0.id == id }),
      let revision = item.history.first(where: { $0.id == revisionID })
    else {
      error = "That version is no longer available."
      return false
    }
    item.body = revision.body
    return save(item)
  }
}

struct History: View {
  let library: Library
  let id: UUID
  @Environment(\.dismiss) private var dismiss
  @State private var selection: UUID?

  var body: some View {
    let item = library.items.first { $0.id == id }
    let versions = item?.history ?? []
    let selected = versions.first { $0.id == selection } ?? versions.first
    VStack(spacing: 0) {
      HStack {
        Image(systemName: "clock.arrow.circlepath").font(.title2).foregroundStyle(.tint)
        VStack(alignment: .leading, spacing: 3) {
          Text("Version History").font(.title2.bold())
          Text(item?.displayTitle ?? "").foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
      }.padding(20)
      Divider()
      if let selected {
        HStack(spacing: 0) {
          List(
            versions,
            selection: Binding(get: { selection ?? versions.first?.id }, set: { selection = $0 })
          ) { version in
            VStack(alignment: .leading, spacing: 5) {
              Text(
                version.replacedAt, format: .dateTime.year().month().day().hour().minute().second()
              )
              .font(.callout.weight(.medium)).monospacedDigit()
              Text(version.body).lineLimit(2).foregroundStyle(.secondary)
            }.padding(.vertical, 5).tag(version.id)
          }.listStyle(.sidebar).frame(width: 220)
          Divider()
          ScrollView([.horizontal, .vertical]) {
            Text(verbatim: selected.body).font(.system(.body, design: .monospaced))
              .textSelection(.enabled).padding(18)
          }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).id(selected.id)
        }
      } else {
        ContentUnavailableView(
          "No previous versions", systemImage: "clock",
          description: Text(
            "When you change the text and save, Memento keeps up to 10 earlier versions on this Mac."
          ))
      }
      Divider()
      HStack {
        if selected != nil {
          Text("Restoring replaces only the text. Your current text stays in history.")
            .font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
        if let selected {
          Button("Restore Text") {
            if library.restore(selected.id, for: id) { dismiss() }
          }.buttonStyle(.borderedProminent)
        }
      }.padding(16)
    }
    .frame(width: 680, height: 440)
    .modifier(Errors(library: library))
  }
}
