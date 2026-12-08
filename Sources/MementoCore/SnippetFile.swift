import Darwin
import Foundation

/// One editing session per instance. A new session can only create a missing file
/// until it loads the existing library and adopts those exact bytes as its baseline.
public final class SnippetFile {
  private let requestedURL: URL
  private let url: URL
  private var baseline: Data?
  public private(set) var folders: [String] = []

  public init(url: URL) {
    requestedURL = url
    // Resolve once so both the stable writer lock and atomic rename use the
    // same physical target, including when another process uses its real path.
    self.url = url.resolvingSymlinksInPath()
  }

  private struct Library: Codable {
    let version: Int
    let snippets: [Snippet]
    let folders: [String]?

    init(snippets: [Snippet], folders: [String] = []) {
      self.snippets = snippets
      let paths = Organization.folderPaths(folders)
      self.folders = paths.isEmpty ? nil : paths
      version = paths.isEmpty ? 1 : 2
    }

    func validate() throws {
      guard (version == 1 && folders == nil) || (version == 2 && folders != nil) else {
        throw FileError.unsupportedVersion
      }
      guard Set(snippets.map(\.id)).count == snippets.count else {
        throw FileError.duplicateIDs
      }
      for snippet in snippets where !snippet.history.isEmpty {
        let history = snippet.history
        guard history.count <= Snippet.historyLimit,
          Set(history.map(\.id)).count == history.count,
          Set(([snippet.body] + history.map(\.body)).map { Data($0.utf8) }).count == history.count
            + 1
        else { throw FileError.invalidHistory }
      }
    }
  }

  private enum FileError: LocalizedError {
    case unsupportedVersion, duplicateIDs, invalidHistory, changed, lossy

    var errorDescription: String? {
      switch self {
      case .unsupportedVersion: "This version of Memento cannot read the library format."
      case .invalidHistory:
        "A snippet has invalid version history. Check the library or restore a backup."
      case .changed:
        "The library changed on disk. Refresh the library and try again."
      case .lossy:
        "The library contains data this version cannot preserve. Check the file or update Memento."
      case .duplicateIDs: "Multiple snippets in the library have the same identifier."
      }
    }
  }

  private func readBytes() throws -> Data? {
    // Foundation leaves dangling links unresolved. Treating one as first launch
    // would replace the link itself when the library is created.
    if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
      throw CocoaError(
        .fileReadUnknown,
        userInfo: [
          NSLocalizedDescriptionKey:
            "The library link is broken or changed. Check its destination and reopen Memento."
        ])
    }
    do {
      return try Data(contentsOf: url)
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    }
  }

  /// Only an absent file means first launch. A saved empty library stays empty.
  public func load() throws -> [Snippet]? {
    guard let data = try readBytes() else {
      folders = []
      baseline = nil
      return nil
    }
    return try adopt(data)
  }

  public static func decode(_ data: Data) throws -> [Snippet] {
    try decodeLibrary(data).items
  }

  /// A missing or unreadable replacement must never become the new write baseline.
  public func reloadIfChanged() throws -> [Snippet]? {
    guard let data = try readBytes() else { throw CocoaError(.fileReadNoSuchFile) }
    guard data != baseline else { return nil }
    return try adopt(data)
  }

  private func adopt(_ data: Data) throws -> [Snippet] {
    let library = try Self.decodeLibrary(data)
    baseline = data
    folders = library.folders
    return library.items
  }

  public static func decodeLibrary(_ data: Data) throws -> (items: [Snippet], folders: [String]) {
    let library = try JSONDecoder().decode(Library.self, from: data)
    try library.validate()
    let folders = Organization.folderPaths(library.folders ?? [])
    // Codable silently drops unknown fields. Check before adopting any local,
    // backup or remote bytes that a later save might replace.
    let encoded = try encode(library.snippets, folders: folders)
    let original = try JSONSerialization.jsonObject(with: data) as? NSDictionary
    let rewritten = try JSONSerialization.jsonObject(with: encoded) as? NSDictionary
    guard let original, original == rewritten || legacyEquivalent(original) == rewritten else {
      throw FileError.lossy
    }
    return (library.snippets, folders)
  }

  // Optional nulls and UUID letter case have the same decoded meaning in legacy
  // files. Normalize only those known fields so even an unknown null is protected.
  private static func legacyEquivalent(_ document: NSDictionary) -> NSDictionary {
    guard var result = document as? [String: Any], result["version"] as? Int == 1,
      var rows = result["snippets"] as? [[String: Any]]
    else { return document }
    for i in rows.indices {
      for key in ["folder", "icon", "fileExtension", "note", "previousBodies"]
      where rows[i][key] is NSNull {
        rows[i].removeValue(forKey: key)
      }
      rows[i]["id"] = (rows[i]["id"] as? String)?.uppercased()
      if var history = rows[i]["previousBodies"] as? [[String: Any]] {
        for j in history.indices {
          history[j]["id"] = (history[j]["id"] as? String)?.uppercased()
        }
        rows[i]["previousBodies"] = history
      }
    }
    result["snippets"] = rows
    return result as NSDictionary
  }

  public func loadOrCreate(_ initial: [Snippet]) throws -> [Snippet] {
    try Self.withWriterLock(at: url) {
      if let existing = try load() { return existing }
      try replace(with: initial)
      return initial
    }
  }

  /// A point-in-time check. Saves repeat it under the writer lock.
  public func checkUnchanged() throws {
    guard try readBytes() == baseline else { throw FileError.changed }
  }

  public func save(_ items: [Snippet], folders: [String]? = nil) throws {
    try Self.withWriterLock(at: url) {
      try checkUnchanged()
      try replace(with: items, folders: folders ?? self.folders)
    }
  }

  public func checkExportDestination(_ destination: URL) throws {
    let target = destination.standardizedFileURL.resolvingSymlinksInPath()
    for library in [requestedURL, url] {
      for reserved in [library, library.appendingPathExtension("lock")] {
        let path = reserved.standardizedFileURL.resolvingSymlinksInPath()
        guard target.path.caseInsensitiveCompare(path.path) != .orderedSame else {
          throw CocoaError(.fileWriteFileExists)
        }
      }
    }
  }

  public func export(_ items: [Snippet], to destination: URL) throws {
    try checkExportDestination(destination)
    try Self.writePrivate(Self.encode(items, folders: folders), to: destination)
  }

  static func validate(_ items: [Snippet]) throws {
    try Library(snippets: items).validate()
  }

  public static func encode(_ items: [Snippet], folders: [String] = []) throws -> Data {
    let library = Library(snippets: items, folders: folders)
    try library.validate()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(library)
  }

  private func replace(with items: [Snippet], folders: [String] = []) throws {
    let data = try Self.encode(items, folders: folders)
    try Self.writePrivate(data, to: url)
    baseline = data
    self.folders = Organization.folderPaths(folders)
  }

  /// Keep private bytes owner-only even before the atomic rename in a shared directory.
  public static func writePrivate(_ data: Data, to destination: URL) throws {
    let directory = destination.deletingLastPathComponent()
    var template = Array(directory.appendingPathComponent(".memento.XXXXXX").path.utf8CString)
    let fd = mkstemp(&template)
    guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
      guard fchmod(fd, 0o600) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
      }
      try handle.write(contentsOf: data)
      try handle.close()
      guard rename(template, destination.path) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
      }
    } catch {
      unlink(template)
      throw error
    }
  }

  public static func withWriterLock<T>(at url: URL, _ operation: () throws -> T) throws -> T {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    // Atomic replacement changes the library inode. Keep a stable sibling so
    // other Memento processes lock the same file across successive replacements.
    let lock = url.appendingPathExtension("lock")
    let fd = open(lock.path, O_CREAT | O_RDWR | O_EXLOCK | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    defer { close(fd) }
    return try operation()
  }
}
