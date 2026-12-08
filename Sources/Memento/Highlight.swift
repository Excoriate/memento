import SwiftUI

/// Keep display ranges in the original text. Folding can change the number of characters.
func highlight(_ text: String, query: String, fuzzy: Bool = false) -> AttributedString {
  var result = AttributedString(text)
  let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
  for token in query.split(whereSeparator: \.isWhitespace) {
    var ranges: [Range<String.Index>] = []
    if let exact = text.range(of: String(token), options: options) {
      ranges = [exact]
    } else if fuzzy {
      var start = text.startIndex
      for character in token {
        guard
          let range = text.range(
            of: String(character), options: options, range: start..<text.endIndex)
        else {
          ranges.removeAll()
          break
        }
        ranges.append(range)
        start = range.upperBound
      }
    }
    for range in ranges {
      if let span = Range(range, in: result) {
        result[span].backgroundColor = Color.yellow.opacity(0.32)
      }
    }
  }
  return result
}
