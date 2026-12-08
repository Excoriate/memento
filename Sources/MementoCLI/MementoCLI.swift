import Foundation
import MementoCore

@main
enum MementoCLI {
  static func main() {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let json = arguments.contains("--json")
    do {
      try run(Command(arguments), json: json)
    } catch {
      let failure =
        error as? CommandError
        ?? CommandError(code: "io", message: error.localizedDescription, status: 1)
      if json {
        try? writeJSON(["ok": false, "error": ["code": failure.code, "message": failure.message]])
      } else {
        try? FileHandle.standardError.write(contentsOf: Data("memento: \(failure.message)\n".utf8))
      }
      exit(failure.status)
    }
  }

  private static func writeJSON(_ fields: [String: Any]) throws {
    var envelope = fields
    envelope["schemaVersion"] = 1
    var bytes = try JSONSerialization.data(
      withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes])
    bytes.append(10)
    try FileHandle.standardOutput.write(contentsOf: bytes)
  }

  private static func run(_ command: Command, json: Bool) throws {
    func output(_ data: [String: Any], _ text: @autoclosure () -> String) throws {
      if json {
        try writeJSON(["ok": true, "data": data])
      } else {
        try FileHandle.standardOutput.write(contentsOf: Data((text() + "\n").utf8))
      }
    }

    switch command.name {
    case "help":
      return try output(["help": Command.help], Command.help)
    case "version":
      let app = Bundle.main.executableURL?.resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      let version =
        app.flatMap { Bundle(url: $0) }?.object(
          forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
      return try output(["version": version], version)
    case "skill", "install":
      let result = try AgentSetup.run([command.name] + command.operands)
      return try output(result.data, result.text)
    default: break
    }

    let standard = URL.applicationSupportDirectory.appending(path: "Memento/snippets.json")
    let override =
      command.options["--library"] ?? ProcessInfo.processInfo.environment["MEMENTO_LIBRARY"]
    guard override != "" else { throw CommandError.usage("Supply a library path.") }
    let url = (override.map { URL(fileURLWithPath: $0) } ?? standard)
      .standardizedFileURL.resolvingSymlinksInPath()
    let isDefault =
      url.path.caseInsensitiveCompare(standard.resolvingSymlinksInPath().path) == .orderedSame
    let file = SnippetFile(url: url)
    if command.name == "add" {
      let result = try add(command.newItem(), to: file)
      if result.created && isDefault {
        DistributedNotificationCenter.default().postNotificationName(
          Notification.Name("io.github.excoriate.Memento.libraryChanged"), object: nil,
          userInfo: nil, deliverImmediately: true)
      }
      return try output(
        ["created": result.created, "item": metadata(result.item)],
        "\(result.created ? "Added" : "Already saved") \(result.item.id)")
    }

    let snapshot = try file.load()
    let items = snapshot ?? []
    switch command.name {
    case "status":
      let connected = isDefault ? syncConfigured(beside: standard) : false
      let state = connected.map { $0 ? "configured" : "disconnected" } ?? "unknown"
      try output(
        [
          "library": url.path, "isDefault": isDefault, "exists": snapshot != nil,
          "count": items.count, "syncConnected": connected as Any, "visibility": "unknown",
        ],
        "\(url.path) (\(snapshot == nil ? "missing" : "\(items.count) snippets"))\nGitHub sync: \(state). Repository visibility: unknown."
      )
    case "list", "search":
      let query = command.operands.first ?? ""
      guard command.name == "list" || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { throw CommandError.usage("Supply a search term.") }
      let matches = Search.results(items, query: query)
      let lines = matches.map { item in
        let path = [item.folder, item.displayTitle].compactMap { $0 }.joined(separator: "/")
        return "\(item.id)\t\(path.debugDescription)\t\(item.tags)"
      }
      try output(
        ["items": matches.map(metadata)],
        lines.isEmpty ? "No matches." : lines.joined(separator: "\n"))
    case "get":
      guard let id = UUID(uuidString: command.operands[0]) else {
        throw CommandError.usage("Supply the full UUID from list or search.")
      }
      guard let item = items.first(where: { $0.id == id }) else {
        throw CommandError(code: "not_found", message: "Snippet ID not found.", status: 3)
      }
      if command.raw {
        return try FileHandle.standardOutput.write(contentsOf: Data(item.body.utf8))
      }
      var detail = metadata(item)
      detail["body"] = item.body
      detail["note"] = item.note as Any
      // Keep Unicode formatting (including emoji joiners), but neutralize terminal controls.
      let controls = CharacterSet(charactersIn: "\u{0}"..."\u{1F}")
        .union(CharacterSet(charactersIn: "\u{7F}"..."\u{9F}"))
        .subtracting(CharacterSet(charactersIn: "\n\t"))
      try output(
        ["item": detail],
        item.displayTitle.debugDescription + "\n"
          + item.body.replacingOccurrences(of: "\r\n", with: "\n")
          .components(separatedBy: controls).joined(separator: "�"))
    default: throw CommandError.usage("Run memento help.")
    }
  }

  private static func metadata(_ item: Snippet) -> [String: Any] {
    [
      "id": item.id.uuidString, "title": item.title, "tags": item.tags,
      "folder": item.folder as Any, "format": item.fileExtension as Any,
    ]
  }

  private static func syncConfigured(beside library: URL) -> Bool? {
    let connection = library.deletingLastPathComponent().appending(path: "GitHub/connection.json")
    do {
      _ = try FileManager.default.attributesOfItem(atPath: connection.path)
      return true
    } catch CocoaError.fileReadNoSuchFile {
      return false
    } catch CocoaError.fileNoSuchFile {
      return false
    } catch {
      return nil
    }
  }

  private static func add(_ candidate: Snippet, to file: SnippetFile) throws -> (
    item: Snippet, created: Bool
  ) {
    // Re-evaluate identity after a competing writer wins. Never replay a stale snapshot.
    for _ in 0..<4 {
      let items = try file.load() ?? []
      let sameName = items.filter {
        $0.title == candidate.title && $0.folder == candidate.folder
          && ($0.fileExtension ?? "") == (candidate.fileExtension ?? "")
      }
      if let existing = sameName.first {
        guard sameName.count == 1, existing.body.utf8.elementsEqual(candidate.body.utf8),
          Set(existing.tags.map(Organization.tagKey))
            == Set(candidate.tags.map(Organization.tagKey))
        else {
          throw CommandError(
            code: "conflict",
            message: "That name is in use. Inspect it with search or choose a new title.",
            status: 4)
        }
        return (existing, false)
      }
      do {
        try file.save(items + [candidate])
        return (candidate, true)
      } catch {
        do { try file.checkUnchanged() } catch { continue }
        throw error
      }
    }
    throw CommandError(code: "conflict", message: "Library is busy. Retry add.", status: 4)
  }
}
