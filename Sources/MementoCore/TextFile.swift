import Foundation

/// Import and export the body only. Markdown and source code stay literal UTF-8.
public enum TextFile {
  private enum FileError: LocalizedError {
    case notFile, invalidText

    var errorDescription: String? {
      switch self {
      case .notFile: "Choose a local text file."
      case .invalidText: "Choose UTF-8 text without binary control characters."
      }
    }
  }

  private static func validate(_ bytes: Data) throws {
    // Permit tabs, line endings and form feeds used in source files.
    guard !bytes.contains(where: { $0 < 32 && ![9, 10, 12, 13].contains($0) || $0 == 127 }) else {
      throw FileError.invalidText
    }
  }

  public static func read(_ url: URL) throws -> Snippet {
    guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else { throw FileError.notFile }
    return try decode(Data(contentsOf: url), named: url)
  }

  /// A directory can change after enumeration. Check and read the same open file.
  public static func readForFolderImport(_ url: URL, limit: Int) throws -> Snippet {
    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { throw FileError.notFile }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? handle.close() }
    var metadata = stat()
    guard fstat(descriptor, &metadata) == 0, (metadata.st_mode & S_IFMT) == S_IFREG,
      metadata.st_size > 0, metadata.st_size <= limit,
      let bytes = try handle.read(upToCount: limit + 1), bytes.count == metadata.st_size
    else { throw FileError.notFile }
    return try decode(bytes, named: url)
  }

  private static func decode(_ bytes: Data, named url: URL) throws -> Snippet {
    try validate(bytes)
    // Keep an initial BOM as content. Reject any lossy UTF-8 repairs on macOS 14.
    let body = String(decoding: bytes, as: UTF8.self)
    guard body.utf8.elementsEqual(bytes) else { throw FileError.invalidText }
    let ext = url.pathExtension
    let icon: Snippet.Icon =
      switch ext.lowercased() {
      case "md", "markdown", "mdown", "mdx": .docs
      case "txt", "text", "log": .writing
      default: .code
      }
    return Snippet(
      title: url.deletingPathExtension().lastPathComponent, body: body, icon: icon,
      fileExtension: ext)
  }

  public static func write(_ item: Snippet, to url: URL) throws {
    guard url.isFileURL else { throw FileError.notFile }
    let bytes = Data(item.body.utf8)
    try validate(bytes)
    try bytes.write(to: url, options: .atomic)
  }

  /// A suggestion for the save panel. An empty imported extension keeps names like Makefile.
  public static func suggestedFilename(for item: Snippet) -> String {
    let unsafe = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
    let raw = item.title.components(separatedBy: unsafe).joined(separator: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    let ext = item.fileExtension ?? "txt"
    let valid =
      ext.utf8.count <= 32
      && ext.allSatisfy {
        $0.isLetter || $0.isNumber || "_+-".contains($0)
      }
    let suffix = valid ? (ext.isEmpty ? "" : "." + ext) : ".txt"
    var stem = ""
    var remaining = 255 - suffix.utf8.count
    for character in raw {
      let size = character.utf8.count
      guard size <= remaining else { break }
      stem.append(character)
      remaining -= size
    }
    return (stem.isEmpty ? "Snippet" : stem) + suffix
  }
}
