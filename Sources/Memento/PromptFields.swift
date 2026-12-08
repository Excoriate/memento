import Foundation

/// Only Remix interprets explicit question markers. Ordinary code braces stay literal.
enum PromptFields {
  private static var marker: Regex<(Substring, Substring)> { /\{\{\?([\p{L}\p{N}_ -]+)\}\}/ }
  static func names(in text: String) -> [String] {
    var seen = Set<String>()
    return text.matches(of: marker).compactMap { match in
      let name = String(match.1)
      return !name.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert(name).inserted
        ? name : nil
    }
  }
  static func fill(_ text: String, with values: [String: String]) -> String {
    text.replacing(marker) { match in
      values[String(match.1)] ?? String(match.0)
    }
  }
}
