import Foundation

public enum Search {
  /// Each term can match a different field. Stable sorting preserves library order on ties.
  public static func results(_ items: [Snippet], query: String) -> [Snippet] {
    let phrase = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
    let terms = phrase.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else {
      return items.filter(\.pinned) + items.filter { !$0.pinned }
    }

    return items.compactMap { item -> (item: Snippet, score: Int)? in
      let title = fold(item.displayTitle)
      let tags = item.tags.map(fold)
      let folder = item.folder.map(fold)
      let initials = fold(initialsOf(item.title))
      var body: String?
      var note: String?
      var score = title == phrase ? 100 : title.hasPrefix(phrase) ? 20 : 0
      for term in terms {
        var best = match(term, in: title)
        if initials.hasPrefix(term) { best = max(best, 70) }
        if let folder { best = max(best, match(term, in: folder) - 20) }
        for tag in tags {
          best = max(best, match(term, in: tag) - 15)
        }
        // Long prompts contain almost any scattered abbreviation by chance.
        // Require a contiguous body match and only scan it when needed.
        if best == 0 {
          if body == nil { body = fold(item.body) }
          if body?.contains(term) != true {
            guard let context = item.note else { return nil }
            if note == nil { note = fold(context) }
            guard note?.contains(term) == true else { return nil }
          }
          best = 10
        }
        score += best
      }
      return (item, score)
    }.sorted { lhs, rhs in
      if lhs.score != rhs.score { return lhs.score > rhs.score }
      return lhs.item.pinned && !rhs.item.pinned
    }.map(\.item)
  }

  /// Rank a command label using the same abbreviations as snippet titles.
  public static func commandScore(_ query: String, in title: String) -> Int {
    let phrase = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !phrase.isEmpty else { return 1 }
    let label = fold(title)
    let initials = fold(initialsOf(title))
    var score = label == phrase ? 100 : 0
    for term in phrase.split(whereSeparator: \.isWhitespace) {
      let best = max(match(String(term), in: label), initials.hasPrefix(term) ? 70 : 0)
      guard best > 0 else { return 0 }
      score += best
    }
    return score
  }

  private static func fold(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
  }

  private static func initialsOf(_ title: String) -> String {
    var initials = ""
    var previous: Character?
    for letter in title {
      if letter.isLetter || letter.isNumber {
        if previous == nil || (letter.isUppercase && previous?.isLowercase == true) {
          initials.append(letter)
        }
        previous = letter
      } else {
        previous = nil
      }
    }
    return initials
  }

  private static func match(_ term: String, in field: String) -> Int {
    if field == term { return 100 }
    if field.hasPrefix(term) { return 90 }
    if let range = field.range(of: term) {
      if range.lowerBound == field.startIndex { return 90 }
      let previous = field[field.index(before: range.lowerBound)]
      return previous.isLetter || previous.isNumber ? 60 : 75
    }

    var next = term.startIndex
    var gaps = 0
    for letter in field {
      if letter == term[next] {
        term.formIndex(after: &next)
        if next == term.endIndex { return max(30, 55 - gaps) }
      } else if next != term.startIndex {
        gaps += 1
      }
    }
    return 0
  }
}
