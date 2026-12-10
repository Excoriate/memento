import AppKit
import MementoCore
import SwiftUI

struct PaletteCommand: Identifiable {
  enum AppAction: Hashable { case quickCopy, settings, agents, importFolder, updates }

  enum ID: Hashable {
    case newSnippet, newPrompt, newFolder, all, pinned
    case folder(String)
    case tag(String)
    case snippet(UUID)
    case app(AppAction)

    @MainActor func apply(to library: Library, open: (AppAction) -> Void) {
      switch self {
      case .newSnippet: library.newSnippet()
      case .newPrompt: library.newPrompt()
      case .newFolder: library.creatingFolder = true
      case .all: library.clearFilters()
      case .pinned:
        library.clearFilters()
        library.pinnedOnly = true
      case .folder(let path):
        library.clearFilters()
        library.folder = path
      case .tag(let tag):
        library.clearFilters()
        library.selectedTags = [tag]
      case .snippet(let id):
        library.clearFilters()
        library.selected = id
        if library.formIDs.contains(id), let item = library.items.first(where: { $0.id == id }) {
          library.use(item)
        }
      case .app(let action): open(action)
      }
    }
  }

  let id: ID
  let title: String
  let symbol: String
  var detail: String = ""
  var hint: String = ""
  var tint: Color = .secondary

  @MainActor static func results(in library: Library, query: String) -> [Self] {
    var rows: [Self] = []
    if !library.blocked && library.editing == nil && !library.creatingFolder {
      rows += [
        Self(id: .newSnippet, title: "New Snippet", symbol: "square.and.pencil", hint: "⌘N"),
        Self(
          id: .newPrompt, title: "New Prompt Form", symbol: "list.bullet.rectangle", hint: "⌥⌘N"),
        Self(id: .newFolder, title: "New Folder", symbol: "folder.badge.plus", hint: "⇧⌘N"),
        Self(id: .app(.importFolder), title: "Import Folder", symbol: "square.and.arrow.down"),
      ]
    }
    rows += [
      Self(
        id: .app(.quickCopy), title: "Quick Copy", symbol: "doc.on.doc",
        hint: library.activeShortcut?.display ?? ""),
      Self(id: .all, title: "Show All Snippets", symbol: "tray"),
      Self(id: .pinned, title: "Show Pinned Snippets", symbol: "pin"),
      Self(id: .app(.settings), title: "Settings", symbol: "gearshape", hint: "⌘,"),
      Self(id: .app(.agents), title: "Set Up AI Agents and CLI", symbol: "terminal"),
      Self(id: .app(.updates), title: "Check for Updates", symbol: "arrow.triangle.2.circlepath"),
    ]
    rows += library.folders.map {
      Self(
        id: .folder($0), title: $0, symbol: "folder.fill", detail: "Folder",
        tint: library.folderColor($0))
    }
    rows += library.tags.map {
      Self(
        id: .tag($0), title: $0, symbol: "tag.fill", detail: "Tag", tint: LibraryColor.tag($0).color
      )
    }
    let counts = Dictionary(grouping: library.items, by: \.displayTitle).mapValues(\.count)
    var positions: [String: Int] = [:]
    for item in library.items {
      let title = item.displayTitle
      var detail = item.folder ?? "Snippet"
      if let count = counts[title], count > 1 {
        positions[title, default: 0] += 1
        detail = "\(positions[title, default: 0])/\(count) · " + detail
      }
      let form = library.formIDs.contains(item.id)
      rows.append(
        Self(
          id: .snippet(item.id), title: title,
          symbol: form ? "list.bullet.rectangle" : item.motif.symbol,
          detail: form ? "Fill · " + detail : detail))
    }
    guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return rows }
    return rows.compactMap { row -> (Self, Int)? in
      let score = Search.commandScore(query, in: row.title)
      return score > 0 ? (row, score) : nil
    }.sorted { $0.1 > $1.1 }.map(\.0)
  }
}

@MainActor final class CommandPanel: NSPanel {
  private static let shared = CommandPanel(
    contentRect: NSRect(x: 0, y: 0, width: 350, height: 500),
    styleMask: [.borderless], backing: .buffered, defer: false)

  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { orderOut(nil) }
  override func resignKey() {
    super.resignKey()
    if isVisible { orderOut(nil) }
  }

  static func show(
    library: Library, quickCopy: @escaping () -> Void,
    settings: @escaping () -> Void, agents: @escaping () -> Void,
    importFolder: @escaping () -> Void,
    updates: @escaping () -> Void
  ) {
    let panel = shared
    if panel.isVisible {
      panel.orderOut(nil)
      return
    }
    panel.title = "Command Palette"
    panel.level = .floating
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isMovableByWindowBackground = true
    let palette = CommandPalette(
      library: library, dismiss: { panel.orderOut(nil) },
      open: { action in
        switch action {
        case .quickCopy: quickCopy()
        case .settings: settings()
        case .agents: agents()
        case .importFolder: importFolder()
        case .updates: updates()
        }
      })
    panel.contentView = NSHostingView(rootView: palette)
    panel.center()
    let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    panel.alphaValue = animate ? 0 : 1
    panel.makeKeyAndOrderFront(nil)
    if animate {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.12
        panel.animator().alphaValue = 1
      }
    }
  }
}

private struct CommandPalette: View {
  let library: Library
  let dismiss: () -> Void
  let open: (PaletteCommand.AppAction) -> Void
  @Namespace private var highlight
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var query = ""
  @State private var selected: PaletteCommand.ID?
  @State private var hovered: PaletteCommand.ID?

  private func run(_ id: PaletteCommand.ID) {
    guard PaletteCommand.results(in: library, query: query).contains(where: { $0.id == id })
    else { return }
    dismiss()
    id.apply(to: library, open: open)
  }

  private func command(_ selector: Selector) -> Bool {
    if selector == #selector(NSResponder.cancelOperation(_:)) {
      dismiss()
      return true
    }
    let rows = PaletteCommand.results(in: library, query: query)
    let index = rows.firstIndex { $0.id == selected } ?? 0
    switch selector {
    case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
      guard !rows.isEmpty else { return true }
      let step = selector == #selector(NSResponder.moveDown(_:)) ? 1 : -1
      let row = rows[min(max(index + step, 0), rows.count - 1)]
      selected = row.id
      NSAccessibility.post(
        element: NSApplication.shared, notification: .announcementRequested,
        userInfo: [
          .announcement: [row.title, row.detail].filter { !$0.isEmpty }.joined(separator: ", "),
          .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    case #selector(NSResponder.insertNewline(_:)):
      if rows.isEmpty { NSSound.beep() } else { run(rows[index].id) }
    default: return false
    }
    return true
  }

  var body: some View {
    let rows = PaletteCommand.results(in: library, query: query)
    let active = rows.first { $0.id == selected }?.id ?? rows.first?.id
    let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
    VStack(spacing: 0) {
      HStack(spacing: 9) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
        SearchInput(
          query: query,
          changed: {
            query = $0
            selected = nil
          }, command: command, choose: { _ in false },
          placeholder: "Search commands and library", label: "Search commands and library",
          fontSize: 15)
      }.padding(.horizontal, 14).frame(height: 40)
        .background(Color(nsColor: .textBackgroundColor), in: Capsule())
        .overlay(Capsule().stroke(.primary.opacity(0.15))).padding(12)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(rows) { row in
              Button {
                run(row.id)
              } label: {
                HStack(spacing: 10) {
                  Image(systemName: row.symbol).foregroundStyle(
                    row.id == active ? Color.white : row.tint
                  ).frame(width: 21).accessibilityHidden(true)
                  Text(row.title).fontWeight(.medium).truncationMode(.middle)
                  Spacer(minLength: 4)
                  if !row.detail.isEmpty {
                    Text(row.detail).font(.caption).truncationMode(.middle).frame(
                      maxWidth: 96, alignment: .trailing)
                  }
                  if row.id == active {
                    Image(systemName: "return").font(.caption).accessibilityHidden(true)
                  }
                  if row.hint.isEmpty && row.id != active {
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                      .accessibilityHidden(true)
                  } else {
                    Text(row.hint).font(.callout)
                  }
                }.lineLimit(1).padding(.horizontal, 12).frame(height: 32)
                  .contentShape(Rectangle())
              }.buttonStyle(.plain)
                .foregroundStyle(row.id == active ? Color.white : Color.primary)
                .background {
                  if row.id == active {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                      .fill(
                        LinearGradient(
                          colors: [
                            Color(red: 0.46, green: 0.32, blue: 0.74),
                            Color(red: 0.38, green: 0.25, blue: 0.67),
                          ], startPoint: .leading, endPoint: .trailing)
                      )
                      .matchedGeometryEffect(id: "selection", in: highlight)
                  } else if hovered == row.id {
                    RoundedRectangle(cornerRadius: 9).fill(.primary.opacity(0.07))
                  }
                }
                .onHover { inside in
                  if inside { hovered = row.id } else if hovered == row.id { hovered = nil }
                }
                .accessibilityAddTraits(row.id == active ? .isSelected : [])
                .help([row.title, row.detail].filter { !$0.isEmpty }.joined(separator: " · "))
            }
          }.padding(.horizontal, 9).animation(
            reduced ? nil : .smooth(duration: 0.14), value: selected)
        }.overlay {
          if rows.isEmpty {
            ContentUnavailableView(
              "No Matches", systemImage: "magnifyingglass",
              description: Text("Try a command, snippet, folder or tag."))
          }
        }.onChange(of: active) { _, id in
          if let id { proxy.scrollTo(id) }
        }
      }
      Divider().padding(.top, 8)
      HStack(spacing: 15) {
        HStack(spacing: 5) {
          KeyCap(text: "↑")
          KeyCap(text: "↓")
          Text("Navigate")
        }
        Spacer()
        Button(action: dismiss) {
          HStack(spacing: 5) {
            Text("Close")
            KeyCap(text: "esc")
          }
        }.buttonStyle(.plain)
        HStack(spacing: 5) {
          Text("Run")
          KeyCap(text: "↩")
        }
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).frame(height: 37)
    }.frame(width: 350, height: 500)
      .background(.regularMaterial, in: shape)
      .clipShape(shape).overlay(shape.strokeBorder(.primary.opacity(0.18)))
  }
}
