import Foundation
import MementoCore

enum AgentSetup {
  static let help = """
    skill [show]                Print the bundled agent skill
    skill status [CLIENT]       Preview links and detect conflicts without changing anything
    skill setup [CLIENT]        Link the CLI and skill for this user (alias: install)
    skill remove [CLIENT]       Remove owned skill links. Only 'all' removes the CLI.
    CLIENT defaults to all. Options: all, codex, claude, opencode, pi, omp.
    Codex and Pi share a link. Start a new agent session after setup.
    """
  static func run(_ arguments: [String]) throws -> (data: [String: Any], text: String) {
    guard let binary = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
      throw AgentInstallation.Problem("Cannot locate the running executable.")
    }
    let setup = AgentInstallation(
      contents: binary.deletingLastPathComponent().deletingLastPathComponent())
    if arguments == ["skill"] || arguments == ["skill", "show"] {
      let text = try String(contentsOf: setup.skill.appending(path: "SKILL.md"), encoding: .utf8)
      return (["skill": text], text)
    }
    let args =
      arguments.first == "install"
      ? ["setup"] + Array(arguments.dropFirst()) : Array(arguments.dropFirst())
    guard let action = args.first, args.count <= 2,
      let client = AgentInstallation.Client(rawValue: args.dropFirst().first ?? "all")
    else { throw CommandError.usage(help) }
    switch action {
    case "status":
      let links = setup.links(client)
      let rows: [[String: Any]] = links.map {
        ["name": $0.label, "path": $0.id, "state": $0.status, "usable": $0.usable]
      }
      return (
        ["links": rows],
        links.map { "\($0.status)  \($0.label)  \($0.id)" }.joined(separator: "\n")
      )
    case "setup":
      let paths = try setup.install(client)
      return (
        ["links": paths],
        (paths + [
          "Start a new agent session. Ensure ~/.local/bin is on PATH, then run memento status --json."
        ]).joined(separator: "\n")
      )
    case "remove":
      let paths = try setup.remove(client)
      return (
        ["removed": paths], "Removed \(paths.count) Memento links. Your snippets are unchanged."
      )
    default: throw CommandError.usage(help)
    }
  }
}
