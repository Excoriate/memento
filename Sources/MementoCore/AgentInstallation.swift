import Darwin
import Foundation

/// Stable links follow app replacements. Never replace a file or adopt a different app's links.
public struct AgentInstallation {
  public let contents: URL
  public init(contents: URL) { self.contents = contents }
  public var executable: URL { contents.appending(path: "Helpers/memento") }
  public var skill: URL { contents.appending(path: "Resources/skills/memento") }

  public enum Client: String, CaseIterable {
    case all, codex, claude, opencode, pi, omp
    public var label: String {
      switch self {
      case .all: "All five agents"
      case .codex: "Codex"
      case .claude: "Claude Code"
      case .opencode: "OpenCode"
      case .pi: "Pi"
      case .omp: "OMP"
      }
    }
  }

  public struct Problem: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
  }

  public struct Link: Identifiable {
    public let label: String
    public let path: URL
    public let target: URL
    public var id: String { path.path }
    public enum State: String { case missing, linked, conflict }
    public var state: State {
      let fm = FileManager.default
      if let current = try? fm.destinationOfSymbolicLink(atPath: path.path) {
        return current == target.path ? .linked : .conflict
      }
      return fm.fileExists(atPath: path.path) ? .conflict : .missing
    }
    public var status: String { state == .linked && !usable ? "broken" : state.rawValue }
    public var usable: Bool {
      guard state == .linked else { return false }
      if target.lastPathComponent == "memento"
        && target.deletingLastPathComponent().lastPathComponent == "Helpers"
      {
        return FileManager.default.isExecutableFile(atPath: path.path)
      }
      return FileManager.default.isReadableFile(atPath: path.appending(path: "SKILL.md").path)
    }
    fileprivate func unlinkIfOwned() throws {
      guard state == .linked else { return }
      // unlink cannot recursively remove a directory even if another installer races us.
      guard unlink(path.path) == 0 else {
        throw Problem("Could not remove \(path.path). Check its permissions.")
      }
    }
  }

  public func links(_ client: Client, home: URL = FileManager.default.homeDirectoryForCurrentUser)
    -> [Link]
  {
    var result = [
      Link(
        label: "Terminal CLI", path: home.appending(path: ".local/bin/memento"), target: executable)
    ]
    func add(_ label: String, _ directory: String) {
      result.append(
        Link(label: label, path: home.appending(path: directory + "/skills/memento"), target: skill)
      )
    }
    if [.all, .codex, .pi].contains(client) { add("Codex and Pi", ".agents") }
    if [.all, .claude].contains(client) { add("Claude Code", ".claude") }
    if [.all, .opencode].contains(client) { add("OpenCode", ".config/opencode") }
    if [.all, .omp].contains(client) { add("OMP", ".omp/agent") }
    return result
  }

  public func install(_ client: Client, home: URL = FileManager.default.homeDirectoryForCurrentUser)
    throws -> [String]
  {
    let fm = FileManager.default
    guard fm.isExecutableFile(atPath: executable.path),
      fm.isReadableFile(atPath: skill.appending(path: "SKILL.md").path)
    else { throw Problem("Run setup from an installed copy of Memento.app.") }
    guard !contents.path.contains("/AppTranslocation/"),
      (try contents.resourceValues(forKeys: [.volumeIsReadOnlyKey])).volumeIsReadOnly != true
    else {
      throw Problem(
        "Move Memento to Applications, eject the disk image and reopen it before setup.")
    }
    let plan = links(client, home: home)
    if let conflict = plan.first(where: { $0.state == .conflict }) {
      throw Problem(
        "An existing file or link at \(conflict.id) was left untouched. Move it before retrying.")
    }
    var created: [Link] = []
    do {
      for link in plan where link.state != .linked {
        try fm.createDirectory(
          at: link.path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: link.id, withDestinationPath: link.target.path)
        created.append(link)
      }
      guard plan.allSatisfy(\.usable) else {
        throw Problem("A link could not be verified. Check the app location and try again.")
      }
    } catch {
      for link in created.reversed() { try link.unlinkIfOwned() }
      throw error
    }
    return plan.map(\.id)
  }

  public func remove(_ client: Client, home: URL = FileManager.default.homeDirectoryForCurrentUser)
    throws -> [String]
  {
    let plan = links(client, home: home).dropFirst(client == .all ? 0 : 1)
    var removed: [String] = []
    for link in plan where link.state == .linked {
      try link.unlinkIfOwned()
      removed.append(link.id)
    }
    return removed
  }
}
