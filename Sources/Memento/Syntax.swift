import SwiftUI

enum Syntax: String, CaseIterable {
  case plain = "Plain text"
  case markdown = "Markdown"
  case javascript = "JavaScript"
  case typescript = "TypeScript"
  case c = "C"
  case cpp = "C++"
  case css = "CSS"
  case go = "Go"
  case html = "HTML"
  case java = "Java"
  case json = "JSON"
  case mermaid = "Mermaid"
  case terraform = "Terraform / HCL"
  case python = "Python"
  case ruby = "Ruby"
  case rust = "Rust"
  case shell = "Shell"
  case sql = "SQL"
  case swift = "Swift"
  case xml = "XML"
  case yaml = "YAML"

  // The first extension is the default for new snippets. Imports keep their exact suffix.
  var extensions: [String] {
    switch self {
    case .plain: ["txt", "text", "log"]
    case .markdown: ["md", "markdown", "mdown", "mdx"]
    case .javascript: ["js", "jsx", "mjs", "cjs"]
    case .typescript: ["ts", "tsx", "mts", "cts"]
    case .c: ["c", "h"]
    case .cpp: ["cpp", "cc", "cxx", "hpp"]
    case .css: ["css"]
    case .go: ["go"]
    case .html: ["html", "htm"]
    case .java: ["java"]
    case .json: ["json"]
    case .mermaid: ["mmd", "mermaid"]
    case .terraform: ["tf", "tfvars", "hcl"]
    case .python: ["py", "pyw"]
    case .ruby: ["rb"]
    case .rust: ["rs"]
    case .shell: ["sh", "bash", "zsh"]
    case .sql: ["sql"]
    case .swift: ["swift"]
    case .xml: ["xml", "svg"]
    case .yaml: ["yaml", "yml"]
    }
  }

  static let pickerExtensions = allCases.flatMap { syntax in
    switch syntax {
    case .terraform, .mermaid: syntax.extensions
    default: Array(syntax.extensions.prefix(1))
    }
  }

  init(fileExtension: String?) {
    let ext = fileExtension?.lowercased() ?? ""
    self = Self.allCases.first { $0.extensions.contains(ext) } ?? .plain
  }

  static func label(for ext: String?) -> String {
    let name = Self(fileExtension: ext).rawValue
    guard let ext, !ext.isEmpty else { return name }
    return "\(name) (.\(ext))"
  }

  enum Ink {
    case keyword, string, comment, number, name
    var color: NSColor {
      switch self {
      case .keyword: .systemPurple
      case .string: .systemRed
      case .comment: .secondaryLabelColor
      case .number: .systemIndigo
      case .name: .systemBlue
      }
    }
  }

  // One left-to-right match consumes the whole string or comment before looking for keywords.
  // Keep groups inside rules noncapturing. Each outer capture identifies its ink.
  private var rules: [(Ink, String)] {
    let block = #"/\*(?s:.*?)(?:\*/|\z)"#
    let quoted = #""(?:\\.|[^"\\\r\n])*+"|'(?:\\.|[^'\\\r\n])*+'"#
    let number = #"\b(?:0x[\da-fA-F]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#
    let literal = #"\b(?:true|false|null|nil|None|True|False)\b"#
    switch self {
    case .plain: return []
    case .markdown:
      return [
        (.string, #"^[ \t]{0,3}```(?s:.*?)(?:^```[^\r\n]*|\z)|`[^`\r\n]+`"#),
        (.keyword, #"^[ \t]{0,3}#{1,6}(?:[ \t].*|$)"#),
        (.comment, #"^[ \t]*>.*"#),
        (.name, #"\[[^\[\]\r\n]+\]\([^\)\r\n]+\)"#),
        (.keyword, #"\*\*[^*\r\n]+\*\*|__[^_\r\n]+__|^[ \t]*[-*+][ \t]"#),
      ]
    case .terraform:
      return [
        (.comment, "#.*|//.*|" + block), (.string, quoted),
        (.name, #"(?<![\w-])[\w-]++(?=[ \t]*(?:=(?!=)|\())"#),
        (
          .keyword,
          #"\b(?:terraform|provider|resource|data|module|variable|output|locals|dynamic|lifecycle|backend|required_providers|moved|import|check|validation|for|in|if|var|local|each|path|self|true|false|null)\b"#
        ),
        (.number, number),
      ]
    case .mermaid:
      return [
        (.comment, "%%.*"), (.string, quoted),
        (
          .keyword,
          #"\b(?:flowchart|graph|sequenceDiagram|classDiagram|stateDiagram(?:-v2)?|erDiagram|journey|gantt|pie|mindmap|timeline|gitGraph|subgraph|end|direction|participant|actor|loop|alt|else|opt|par|note|classDef|class|style|linkStyle|LR|RL|TD|TB|BT)\b"#
        ),
        (.name, #"(?:<)?(?:-+\.+-+|-{1,}|={2,})(?:>>?|x|o)|-{3,}|={3,}"#),
      ]
    case .html, .xml:
      return [
        (.comment, #"<!--(?s:.*?)(?:-->|\z)"#), (.keyword, #"</?[\w:-]+"#),
        (.string, quoted), (.name, #"(?<![\w:-])[\w:-]++(?=[ \t]*=)"#),
      ]
    case .css:
      return [
        (.comment, block), (.string, quoted), (.name, #"(?<![\w-])[\w-]++(?=\s*:)"#),
        (.number, #"#[a-fA-F0-9]{3,8}\b|\d+(?:\.\d+)?"#),
      ]
    case .json, .yaml:
      var result: [(Ink, String)] = []
      if self == .yaml {
        result += [(.comment, "#.*"), (.name, #"^[ \t]*+(?:-[ \t]++)?[\w.-]++(?=[ \t]*:)"#)]
      }
      return result + [
        (.name, "(?:" + quoted + #")(?=\s*:)"#), (.string, quoted),
        (.keyword, literal), (.number, number),
      ]
    default: break
    }
    let comments: String
    switch self {
    case .python, .ruby, .shell: comments = "#.*"
    case .sql: comments = "--.*|" + block
    default: comments = "//.*|" + block
    }
    let words: String
    switch self {
    case .javascript, .typescript:
      words =
        "const let var function class extends new this import export from default async await return throw try catch finally if else switch case break continue for of in while do typeof instanceof void delete yield undefined interface type enum implements readonly public private protected as satisfies string number boolean"
    case .swift:
      words =
        "let var func class struct enum protocol extension import return throw throws try catch if else guard switch case default break continue for in while do public private fileprivate internal static final override self init async await actor some any where as is defer"
    case .python:
      words =
        "def class import from as return yield raise try except finally if elif else for in while with break continue pass lambda async await and or not is global nonlocal assert match case"
    case .shell:
      words =
        "if then else elif fi for in do done while case esac function return export local set echo exit source"
    case .ruby:
      words =
        "def class module end return yield raise rescue if elsif else unless do while require include self attr_reader"
    case .go:
      words =
        "package import func type struct interface var const return if else for range switch case default go chan defer select map break continue"
    case .rust:
      words =
        "fn let mut pub struct impl trait enum mod use crate self match if else for in loop while return async await move ref const type where as"
    case .sql:
      words =
        "select from where as join left right inner outer on and or not in is null group by order asc desc having limit offset insert into values update set delete create alter drop table index distinct union all with case when then else end primary key"
    default:
      words =
        "class struct enum interface import package extends implements public private protected static final const void int long float double char bool boolean auto new delete this return throw try catch if else for while do switch case default break continue namespace using template include typedef sizeof"
    }
    let keywords = #"\b(?:"# + words.replacingOccurrences(of: " ", with: "|") + #")\b"#
    let strings = quoted + #"|`(?:\\(?s:.)|[^`\\])*+`"#
    return [
      (.comment, comments), (.string, strings), (.keyword, keywords), (.keyword, literal),
      (.number, number), (.name, #"(?<![\w$])[\w$]++(?=\s*\()"#),
    ]
  }

  private static let patterns = Dictionary(
    uniqueKeysWithValues: allCases.filter { $0 != .plain }.map { syntax in
      let rules = syntax.rules
      let pattern = rules.map { "(" + $0.1 + ")" }.joined(separator: "|")
      var options: NSRegularExpression.Options = [.anchorsMatchLines]
      if syntax == .sql { options.insert(.caseInsensitive) }
      return (
        syntax, (try! NSRegularExpression(pattern: pattern, options: options), rules.map(\.0))
      )
    })

  static let byteLimit = 64 * 1024

  func tokens(in text: String) -> [(range: NSRange, ink: Ink)] {
    guard self != .plain, text.utf8.count <= Self.byteLimit, let (regex, inks) = Self.patterns[self]
    else { return [] }
    var tokens: [(NSRange, Ink)] = []
    regex.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) {
      match, _, stop in
      guard let match,
        let i = inks.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound })
      else { return }
      tokens.append((match.range, inks[i]))
      if tokens.count == 4000 { stop.pointee = true }
    }
    return tokens
  }

  func preview(_ text: String, query: String = "") -> AttributedString {
    var result = highlight(text, query: query)
    for token in tokens(in: text) {
      if let range = Range(token.range, in: result) {
        result[range].foregroundColor = Color(nsColor: token.ink.color)
      }
    }
    return result
  }
}
