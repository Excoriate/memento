import Darwin
import Foundation

/// One editing session per instance. A new session can only create a missing file
/// until it loads the existing library and adopts those exact bytes as its baseline.
public final class SnippetFile {
  private let url: URL
  private var baseline: Data?
  public private(set) var folders: [String] = []

  public init(url: URL) {
    self.url = url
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
    case unsupportedVersion, duplicateIDs, invalidHistory, changed

    var errorDescription: String? {
      switch self {
      case .unsupportedVersion: "This version of Memento cannot read the library format."
      case .invalidHistory:
        "A snippet has invalid version history. Check the library or restore a backup."
      case .changed:
        "The library changed on disk. Copy any unsaved text, reopen Memento, and apply your changes again."
      case .duplicateIDs: "Multiple snippets in the library have the same identifier."
      }
    }
  }

  private func readBytes() throws -> Data? {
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
    let library = try Self.decodeLibrary(data)
    baseline = data
    folders = library.folders
    return library.items
  }

  public static func decode(_ data: Data) throws -> [Snippet] {
    try decodeLibrary(data).items
  }

  public static func decodeLibrary(_ data: Data) throws -> (items: [Snippet], folders: [String]) {
    let library = try JSONDecoder().decode(Library.self, from: data)
    try library.validate()
    return (library.snippets, Organization.folderPaths(library.folders ?? []))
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
    for reserved in [url, url.appendingPathExtension("lock")] {
      let path = reserved.standardizedFileURL.resolvingSymlinksInPath()
      guard target.path.caseInsensitiveCompare(path.path) != .orderedSame else {
        throw CocoaError(.fileWriteFileExists)
      }
    }
  }

  public func export(_ items: [Snippet], to destination: URL) throws {
    try checkExportDestination(destination)
    try Self.encode(items, folders: folders).write(to: destination, options: .atomic)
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
    try data.write(to: url, options: .atomic)
    baseline = data
    self.folders = Organization.folderPaths(folders)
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
