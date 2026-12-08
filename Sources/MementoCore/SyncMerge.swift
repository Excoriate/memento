import CryptoKit
import Foundation

public enum SyncMerge {
  /// A path present at the last sync survives only if both devices kept it.
  /// A new descendant recreates its ancestors even if the other device removed them.
  public static func folders(base: [String], local: [String], remote: [String]) -> [String] {
    let here = Set(local)
    let there = Set(remote)
    let added = here.union(there).subtracting(base)
    return Organization.folderPaths(Array(added.union(here.intersection(there))))
  }

  /// Keep local order. A deletion wins only when the surviving side is unchanged.
  /// If both sides edited the same snippet, keep the remote edit as a separate snippet.
  public static func merge(base: [Snippet], local: [Snippet], remote: [Snippet]) throws -> [Snippet]
  {
    for items in [base, local, remote] { try SnippetFile.validate(items) }
    let ancestors = Dictionary(uniqueKeysWithValues: base.map { ($0.id, $0) })
    let incoming = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
    let localIDs = Set(local.map(\.id))
    var merged: [Snippet] = []
    var conflicts: [Snippet] = []

    // Swift equality folds canonically equivalent spellings. Compare the entire
    // serialized record so even a change confined to notes or history survives.
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    func unchanged(_ item: Snippet) throws -> Bool {
      guard let ancestor = ancestors[item.id] else { return false }
      return try encoder.encode(item) == encoder.encode(ancestor)
    }

    for item in local {
      guard let other = incoming[item.id] else {
        if try !unchanged(item) { merged.append(item) }
        continue
      }
      if try unchanged(item) {
        merged.append(other)
      } else {
        merged.append(item)
        if try !unchanged(other), try encoder.encode(item) != encoder.encode(other) {
          conflicts.append(other)
        }
      }
    }
    for item in remote where !localIDs.contains(item.id) {
      if try !unchanged(item) { merged.append(item) }
    }

    var retained = Dictionary(uniqueKeysWithValues: merged.map { ($0.id, $0) })
    for conflict in conflicts {
      let bytes = try encoder.encode(conflict)
      var attempt = 0
      while true {
        let id = conflictID(bytes, attempt: attempt)
        let copy = conflict.identified(by: id)
        if let existing = retained[id] {
          if try encoder.encode(existing) == encoder.encode(copy) { break }
        } else if ancestors[id] == nil {
          merged.append(copy)
          retained[id] = copy
          break
        }
        attempt += 1
      }
    }
    return merged
  }

  // A retry after saving only one side must recognize its own copy without
  // coalescing unrelated snippets that happen to have identical content.
  // UUIDv8 uses an application-defined digest, with RFC version and variant bits.
  private static func conflictID(_ bytes: Data, attempt: Int) -> UUID {
    var hash = SHA256()
    hash.update(data: Data("Memento/conflict/\(attempt)/".utf8))
    hash.update(data: bytes)
    var b = Array(hash.finalize().prefix(16))
    b[6] = (b[6] & 0x0f) | 0x80
    b[8] = (b[8] & 0x3f) | 0x80
    return UUID(
      uuid: (
        b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
        b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
      ))
  }
}
