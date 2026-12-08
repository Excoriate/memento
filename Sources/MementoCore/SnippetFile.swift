import Darwin
import Foundation

/// One editing session per instance. A new session can only create a missing file
/// until it loads the existing library and adopts those exact bytes as its baseline.
public final class SnippetFile {
  private let url: URL
  private var baseline: Data?

  public init(url: URL) {
    self.url = url
  }

  private struct Library: Codable {
    let version: Int
    let snippets: [Snippet]

    func validate() throws {
      guard version == 1 else { throw FileError.unsupportedVersion }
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
      baseline = nil
      return nil
    }
    let library = try JSONDecoder().decode(Library.self, from: data)
    try library.validate()
    baseline = data
    return library.snippets
  }

  public func loadOrCreate(_ initial: [Snippet]) throws -> [Snippet] {
    try withWriterLock {
      if let existing = try load() { return existing }
      try replace(with: initial)
      return initial
    }
  }

  public func save(_ items: [Snippet]) throws {
    try withWriterLock {
      guard try readBytes() == baseline else { throw FileError.changed }
      try replace(with: items)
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
    try encoded(items).write(to: destination, options: .atomic)
  }

  private func encoded(_ items: [Snippet]) throws -> Data {
    let library = Library(version: 1, snippets: items)
    try library.validate()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(library)
  }
  private func replace(with items: [Snippet]) throws {
    let data = try encoded(items)
    try data.write(to: url, options: .atomic)
    baseline = data
  }

  private func withWriterLock<T>(_ operation: () throws -> T) throws -> T {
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
