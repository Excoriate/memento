import Foundation

enum Diagram {
  static func sources(in text: String, fileExtension: String?) -> [String] {
    let syntax = Syntax(fileExtension: fileExtension)
    guard syntax == .mermaid || syntax == .plain || syntax == .markdown else { return [] }
    if syntax != .mermaid && !text.contains("```") && !text.contains("~~~") {
      // The editor asks on every keystroke. Inspect only the first statement for raw charts.
      var remaining = text[...]
      while true {
        remaining = remaining.drop { $0.isWhitespace || $0 == "\u{feff}" }
        guard remaining.hasPrefix("%%") else { break }
        remaining = remaining.drop { !$0.isNewline }
      }
      guard remaining.hasPrefix("graph") || remaining.hasPrefix("flowchart") else { return [] }
      let line = remaining.prefix { !$0.isNewline }
      return line.range(
        of: #"^(?:flowchart|graph)\s+(?:TB|TD|BT|RL|LR)(?:\s|;|$)"#, options: .regularExpression)
        == nil ? [] : [text]
    }
    let source = text.trimmingCharacters(
      in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
    guard !source.isEmpty else { return [] }
    if syntax == .mermaid { return [source] }

    // Track non-Mermaid fences too. Documentation often quotes a whole fenced example.
    var fence: (marker: Character, length: Int, mermaid: Bool)?
    var body: [Substring] = []
    var diagrams: [String] = []
    for line in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let trimmed = line.drop(while: \.isWhitespace)
      if let open = fence {
        let run = trimmed.prefix { $0 == open.marker }
        if run.count >= open.length && trimmed.dropFirst(run.count).allSatisfy(\.isWhitespace) {
          if open.mermaid { diagrams.append(body.joined(separator: "\n")) }
          body.removeAll()
          fence = nil
        } else if open.mermaid {
          body.append(line)
        }
      } else if let marker = trimmed.first, marker == "`" || marker == "~" {
        let length = trimmed.prefix { $0 == marker }.count
        guard length >= 3 else { continue }
        let info = trimmed.dropFirst(length).split(whereSeparator: \.isWhitespace).first
        fence = (marker, length, info?.lowercased() == "mermaid")
      }
    }
    if fence?.mermaid == true { diagrams.append(body.joined(separator: "\n")) }
    return diagrams
  }
}
