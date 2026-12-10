import Foundation

/// A read-only interpretation of the original Markdown. Answers belong to one invocation.
public struct PromptForm: Sendable {
  public enum Mode: String, CaseIterable, Sendable {
    case automatic, form, plain
  }

  public static let formDirective = "<!-- memento:form -->"
  public static let plainDirective = "<!-- memento:plain -->"

  public static func mode(in body: String) -> Mode {
    switch body.prefix(while: { !$0.isNewline }).trimmingCharacters(in: .whitespaces) {
    case formDirective: .form
    case plainDirective: .plain
    default: .automatic
    }
  }

  public static func settingMode(_ mode: Mode, in body: String) -> String {
    let current = Self.mode(in: body)
    guard current != mode else { return body }
    let ending = body.first(where: \.isNewline).map(String.init) ?? "\n"
    let source =
      current == .automatic ? body : String(body.drop(while: { !$0.isNewline }).dropFirst())
    switch mode {
    case .automatic: return source
    case .form: return formDirective + ending + source
    case .plain: return plainDirective + ending + source
    }
  }

  public struct Field: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let hint: String
    public let required: Bool
  }

  public let fields: [Field]
  private let lines: [Line]

  private struct Line: Sendable {
    let source: Substring
    var level = 0
    var slots: [(range: Range<String.Index>, field: Field)] = []
  }

  public init?(snippet: Snippet) {
    let body = snippet.body
    guard body.contains("{{?") || body.contains("[") else { return nil }
    let mode = Self.mode(in: body)
    let optedIn = mode == .form
    guard mode != .plain,
      optedIn
        || ["md", "markdown", "mdown", "mdx"].contains(snippet.fileExtension?.lowercased() ?? "")
    else { return nil }

    // A standalone Markdown shortcut link can have a definition later in the file.
    func referenceKey(_ label: Substring) -> String {
      label.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
    let references = Set(body.matches(of: /\[([^\[\]\r\n]+)\]:/).map { referenceKey($0.1) })
    var lines: [Line] = []
    var fence: Substring?
    var heading: String?
    var labels = Set<String>()
    var rest = body[...]
    if optedIn { rest = rest.drop(while: { !$0.isNewline }).dropFirst() }
    while !rest.isEmpty {
      let content = rest.prefix { !$0.isNewline }
      let end = rest.index(content.endIndex, offsetBy: 1, limitedBy: rest.endIndex) ?? rest.endIndex
      lines.append(Line(source: rest[..<end]))
      rest = rest[end...]
      let index = lines.count - 1
      let text = content.drop(while: { $0 == " " })
      let indent = content.distance(from: content.startIndex, to: text.startIndex)
      if let delimiter = fence {
        if indent < 4, text.hasPrefix(delimiter),
          text.drop(while: { $0 == delimiter.first }).allSatisfy(\.isWhitespace)
        {
          fence = nil
        }
        continue
      }
      guard !text.isEmpty else { continue }
      let previousHeading = heading
      heading = nil
      guard indent < 4,
        text.first != "\t"
      else { continue }
      if text.hasPrefix("```") || text.hasPrefix("~~~") {
        fence = text.prefix { $0 == text.first }
        continue
      }
      if let match = text.wholeMatch(of: /(#{1,6})[ \t]+(.+)/) {
        lines[index].level = match.1.count
        heading = match.2.trimmingCharacters(in: .whitespaces)
      }

      if optedIn {
        for match in text.matches(of: /\{\{\?([\p{L}\p{N}_ -]+)(\|optional)?\}\}/) {
          let name = match.1.trimmingCharacters(in: .whitespaces)
          guard !name.isEmpty else { continue }
          let field = Field(id: name, label: name, hint: "", required: match.2 == nil)
          lines[index].slots.append((match.range, field))
        }
      }
      if let label = previousHeading, !label.isEmpty, lines[index].slots.isEmpty,
        let match = text.wholeMatch(of: /\[([^\[\]]+)\][ \t]*/)
      {
        let hint = match.1.trimmingCharacters(in: .whitespaces)
        guard !references.contains(referenceKey(match.1)), !hint.isEmpty,
          optedIn || hint.contains(where: \.isWhitespace)
        else { continue }
        let field = Field(id: "|\(index)", label: label, hint: hint, required: labels.isEmpty)
        labels.insert(label)
        let range = text.startIndex..<text.index(after: match.1.endIndex)
        lines[index].slots.append((range, field))
      }
    }

    guard optedIn || labels.count >= 2 else { return nil }
    var fields: [Field] = []
    var indices: [String: Int] = [:]
    for line in lines {
      for (_, field) in line.slots {
        if let position = indices[field.id] {
          if field.required { fields[position] = field }
        } else {
          indices[field.id] = fields.count
          fields.append(field)
        }
      }
    }
    guard !fields.isEmpty else { return nil }
    self.fields = fields
    self.lines = lines
  }

  public func isComplete(_ values: [String: String]) -> Bool {
    fields.allSatisfy { !$0.required || !(values[$0.id] ?? "").allSatisfy(\.isWhitespace) }
      && !render(values).allSatisfy(\.isWhitespace)
  }

  public func render(_ values: [String: String]) -> String {
    // Suppress a heading only when removing slots emptied its entire subtree.
    var headings: [Int] = []
    var parents: [(heading: Int, parent: Int?)] = []
    var emptied = Set<Int>()
    var occupied = Set<Int>()
    var omitted = Set<Int>()
    var output: [String] = []
    for (index, line) in lines.enumerated() {
      if line.level > 0 {
        while let last = headings.last, lines[last].level >= line.level { headings.removeLast() }
        parents.append((index, headings.last))
        headings.append(index)
      }
      var result = ""
      var tail = line.source
      for (range, field) in line.slots {
        result += tail[..<range.lowerBound]
        if let value = values[field.id], !value.allSatisfy(\.isWhitespace) {
          result += value
          // The title itself can carry the only answer in a section.
          if line.level > 0 { occupied.insert(index) }
        }
        tail = tail[range.upperBound...]
      }
      result += tail
      output.append(result)
      let blankTitle =
        line.level > 0 && !occupied.contains(index)
        && result.allSatisfy { $0 == "#" || $0.isWhitespace }
      if blankTitle || result.allSatisfy(\.isWhitespace) {
        if !line.slots.isEmpty {
          omitted.insert(index)
          if let heading = headings.last { emptied.insert(heading) }
        }
      } else if line.level == 0, let heading = headings.last {
        occupied.insert(heading)
      }
    }
    for (heading, parent) in parents.reversed() {
      if emptied.contains(heading) && !occupied.contains(heading) {
        omitted.insert(heading)
        if let parent { emptied.insert(parent) }
      } else if let parent {
        occupied.insert(parent)
      }
    }
    guard !omitted.isEmpty else { return output.joined() }

    // Only remove separators adjacent to omitted blocks. Never trim answer text.
    var kept: [Int] = []
    var skippingBlankLines = false
    for index in lines.indices {
      if omitted.contains(index) {
        skippingBlankLines = true
        continue
      }
      if skippingBlankLines && lines[index].source.allSatisfy(\.isWhitespace) { continue }
      skippingBlankLines = false
      kept.append(index)
    }
    if skippingBlankLines {
      while let last = kept.last, lines[last].source.allSatisfy(\.isWhitespace) {
        kept.removeLast()
      }
      if let last = kept.last, lines.last?.source.last?.isNewline != true,
        let ending = lines[last].source.last, ending.isNewline
      {
        // A trailing answer CR and a template LF can form one Swift Character.
        output[last].unicodeScalars.removeLast(ending.unicodeScalars.count)
      }
    }
    return kept.map { output[$0] }.joined()
  }
}
