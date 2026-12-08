import Foundation

public enum Organization {
  public static func folder(_ raw: String) -> String? {
    let path = raw.split(separator: "/")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .joined(separator: "/")
    return path.isEmpty ? nil : path
  }

  /// Folders derive from their contents, including ancestors with no direct snippets.
  public static func folders(in items: [Snippet]) -> [String] {
    var paths = Set<String>()
    for item in items {
      guard let path = item.folder.flatMap(folder) else { continue }
      var parent = ""
      for component in path.split(separator: "/") {
        parent += (parent.isEmpty ? "" : "/") + component
        paths.insert(parent)
      }
    }
    return paths.sorted {
      $0.split(separator: "/").lexicographicallyPrecedes($1.split(separator: "/"))
    }
  }

  public static func contains(_ item: Snippet, in folder: String) -> Bool {
    guard let parent = self.folder(folder), let path = item.folder.flatMap(self.folder) else {
      return false
    }
    return isWithin(path, parent)
  }

  private static func isWithin(_ path: String, _ parent: String) -> Bool {
    path == parent || path.hasPrefix(parent + "/")
  }

  /// Replace the selected prefix once. Moving to root keeps each child's relative path.
  public static func moveFolder(_ old: String, to path: String, in items: [Snippet]) -> [Snippet] {
    guard let source = folder(old) else { return items }
    let destination = folder(path) ?? ""
    return items.map { item in
      guard let current = item.folder.flatMap(folder), isWithin(current, source) else {
        return item
      }
      var moved = item
      moved.folder = folder(destination + current.dropFirst(source.count))
      return moved
    }
  }

  public static func tags(_ raw: String) -> [String] {
    uniqueTags(raw.components(separatedBy: ","))
  }

  public static func uniqueTags(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.compactMap { raw in
      let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, seen.insert(tagKey(name)).inserted else { return nil }
      return name
    }
  }

  public static func tagKey(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
      .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
  }

  public static func renameTag(_ old: String, to name: String, in items: [Snippet]) -> [Snippet] {
    let source = tagKey(old)
    let replacement = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let target = tagKey(replacement)
    guard !source.isEmpty, items.contains(where: { $0.tags.contains { tagKey($0) == source } })
    else { return items }
    return items.map { item in
      var updated = item
      var inserted = false
      updated.tags = item.tags.compactMap { tag in
        let key = tagKey(tag)
        guard key == source || (!target.isEmpty && key == target) else { return tag }
        guard !replacement.isEmpty, !inserted else { return nil }
        inserted = true
        return replacement
      }
      return updated
    }
  }
}
