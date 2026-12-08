import AppKit
import MementoCore

@MainActor @Observable final class GitHubSync {
  private struct Connection: Codable {
    let repository: GitHubRepository
    var automatic = false
    var base: [Snippet] = []
    var baseFolders: [String]?
    var lastSync: Date?
    var uploadPending = false
  }

  private let library: Library
  private let file: URL
  private var connection: Connection?
  private var savedBytes: Data?
  private(set) var busy = false
  private(set) var message: String?
  private(set) var failed = false
  var repository: GitHubRepository? { connection?.repository }
  var automatic: Bool { connection?.automatic == true }
  var lastSync: Date? { connection?.lastSync }

  init(
    library: Library, directory: URL = URL.applicationSupportDirectory.appending(path: "Memento")
  ) {
    self.library = library
    file = directory.appending(path: "GitHub/connection.json")
    do {
      let bytes = try Data(contentsOf: file)
      connection = try JSONDecoder().decode(Connection.self, from: bytes)
      savedBytes = bytes
    } catch CocoaError.fileReadNoSuchFile {
      // Sync is opt-in.
    } catch {
      report(error)
    }
  }

  private func withCurrentConnection(_ change: () throws -> Void) throws {
    try SnippetFile.withWriterLock(at: file) {
      let disk: Data?
      do { disk = try Data(contentsOf: file) } catch CocoaError.fileReadNoSuchFile { disk = nil }
      guard disk == savedBytes else {
        throw Problem("GitHub settings changed on disk. Reopen Memento before syncing.")
      }
      try change()
    }
  }

  private func persist(_ next: Connection, token: String? = nil) throws {
    let bytes = try JSONEncoder().encode(next)
    try withCurrentConnection {
      if let token { try SyncCredential.save(token, for: next.repository.id) }
      do { try SnippetFile.writePrivate(bytes, to: file) } catch {
        if token != nil { try SyncCredential.remove(next.repository.id) }
        throw error
      }
      savedBytes = bytes
      connection = next
    }
  }

  func setAutomatic(_ enabled: Bool) {
    guard !busy, var next = connection else { return }
    next.automatic = enabled
    do { try persist(next) } catch { report(error) }
  }

  func disconnect() {
    guard !busy, let repository else { return }
    do {
      try withCurrentConnection {
        try SyncCredential.remove(repository.id)
        try FileManager.default.removeItem(at: file)
        savedBytes = nil
      }
      connection = nil
      message = nil
      failed = false
    } catch { report(error) }
  }

  func connect(name: String, token: String) async {
    guard !busy, connection == nil else { return }
    busy = true
    defer { busy = false }
    do {
      let api = try GitHubAPI(repository: name, token: token)
      let repo = try await api.repositoryInfo()
      let visibility = repo.isPrivate ? "private" : "PUBLIC"
      let alert = NSAlert()
      alert.messageText = "Sync with \(visibility) repository \(repo.name)?"
      alert.informativeText = """
        Memento will merge this Mac’s entire library with memento/snippets.json on \(repo.branch). \
        Commits include folder names, notes and version history in plain text. Deleted text can remain in Git history.
        """ + (repo.isPrivate ? "" : "\n\nAnyone on the internet will be able to read it.")
      if !repo.isPrivate { alert.alertStyle = .warning }
      alert.addButton(withTitle: "Cancel")
      alert.addButton(withTitle: repo.isPrivate ? "Connect and sync" : "Publish library and sync")
      guard alert.runModal() == .alertSecondButtonReturn else { return }
      try configure(repo, token: token)
      try await exchange(using: api, background: false)
    } catch { report(error) }
  }

  func configure(_ repo: GitHubRepository, token: String? = nil) throws {
    try persist(Connection(repository: repo), token: token)
  }

  func sync(background: Bool = false) async {
    guard !busy, let repo = repository else { return }
    if background && (!automatic || library.editing != nil) { return }
    busy = true
    defer { busy = false }
    do {
      let api = try GitHubAPI(repository: repo.name, token: SyncCredential.read(repo.id))
      try await exchange(using: api, background: background)
    } catch { report(error) }
  }

  private func report(_ error: Error) {
    failed = true
    message = error.localizedDescription
  }

  private struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  // Refuse to overwrite fields written by a newer client that this build would discard.
  static func readLibrary(_ bytes: Data) throws -> (items: [Snippet], folders: [String]) {
    try SnippetFile.decodeLibrary(bytes)
  }

  func exchange(using api: GitHubAPI, background: Bool) async throws {
    guard var state = connection, !library.blocked else {
      throw Problem("Open a writable library before syncing.")
    }
    let repo = state.repository
    guard try await api.repositoryInfo() == repo else {
      throw Problem(
        "The repository, visibility or default branch changed. Disconnect and review the destination again."
      )
    }
    let remoteFile = try await api.read(repo)
    guard
      remoteFile != nil
        || state.lastSync == nil && state.base.isEmpty && (state.baseFolders ?? []).isEmpty
    else {
      throw Problem(
        "The GitHub library is missing. Restore the file or reconnect to start a new merge.")
    }
    let (remote, remoteFolders) = try remoteFile.map { try Self.readLibrary($0.data) } ?? ([], [])
    guard library.editing == nil, library.deleting == nil else {
      throw Problem("Finish editing or deleting the snippet, then sync again.")
    }
    guard library.refreshFromDisk() else {
      throw Problem(library.error ?? "Could not refresh the library.")
    }
    let local = library.items
    let localFolders = library.savedFolders
    let localBytes = try SnippetFile.encode(local, folders: localFolders)
    if state.uploadPending,
      try localBytes != SnippetFile.encode(remote, folders: remoteFolders)
    {
      guard !background else {
        throw Problem("Review the interrupted sync. Choose Sync Now to review.")
      }
      let alert = NSAlert()
      alert.messageText = "Review the interrupted sync"
      alert.informativeText =
        "The last upload could not be confirmed. Merging may restore folders or text changed or deleted on another Mac. Review the repository first if you are unsure."
      alert.addButton(withTitle: "Cancel")
      alert.addButton(withTitle: "Merge and sync")
      guard alert.runModal() == .alertSecondButtonReturn else { return }
    }
    let merged = try SyncMerge.merge(base: state.base, local: local, remote: remote)
    let folders = SyncMerge.folders(
      base: state.baseFolders ?? [], local: localFolders, remote: remoteFolders)
    let kept = Set(merged.map(\.id))
    let removedFolders = Set(localFolders + remoteFolders).subtracting(folders)
    let removed =
      (local + remote).filter { !kept.contains($0.id) }.map(\.displayTitle)
      + removedFolders.sorted().map { "Saved folder: \($0)" }
    if !removed.isEmpty {
      guard !background else {
        throw Problem("Deletions need review. Choose Sync Now in GitHub settings.")
      }
      let alert = NSAlert()
      alert.messageText = "Apply \(removed.count) deletion(s) across devices?"
      alert.informativeText =
        removed.prefix(8).joined(separator: "\n")
        + (removed.count > 8 ? "\n…and \(removed.count - 8) more." : "")
      alert.addButton(withTitle: "Cancel")
      alert.addButton(withTitle: "Apply deletions")
      guard alert.runModal() == .alertSecondButtonReturn else { return }
    }
    // Modal review runs a nested event loop. A notification can advance the
    // file baseline while the merge still refers to the previous snapshot.
    guard library.editing == nil, library.deleting == nil,
      try SnippetFile.encode(library.items, folders: library.savedFolders) == localBytes
    else { throw Problem("The library changed during review. Sync again.") }
    try withCurrentConnection { try library.file.checkUnchanged() }
    let data = try SnippetFile.encode(merged, folders: folders)
    if localBytes != data {
      guard library.store(merged, folders: folders) else {
        throw Problem(library.error ?? "Could not save the merge.")
      }
    }
    func byID(_ items: [Snippet]) -> [Snippet] {
      items.sorted { $0.id.uuidString < $1.id.uuidString }
    }
    let differs =
      try SnippetFile.encode(byID(remote), folders: remoteFolders)
      != SnippetFile.encode(byID(merged), folders: folders)
    if remoteFile == nil || differs {
      // Record the observed remote before sending. A lost response can mean a successful commit.
      state.base = remote
      state.baseFolders = remoteFolders
      state.uploadPending = true
      try persist(state)
      try await api.write(data, replacing: remoteFile?.sha, in: repo)
    }
    state.uploadPending = false
    state.base = merged
    state.baseFolders = folders
    state.lastSync = .now
    try persist(state)
    guard library.refreshFromDisk() else {
      throw Problem(library.error ?? "Could not refresh the library.")
    }
    failed = false
    message =
      try SnippetFile.encode(library.items, folders: library.savedFolders) == data
      ? "Synced \(merged.count) snippets." : "New local changes are waiting for the next sync."
  }
}
