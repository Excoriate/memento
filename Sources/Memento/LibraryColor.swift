import MementoCore
import SwiftUI

enum LibraryColor: String, CaseIterable {
  case orange, red, pink, purple, indigo, blue, teal, green

  var color: Color {
    switch self {
    case .orange: .orange
    case .red: .red
    case .pink: .pink
    case .purple: .purple
    case .indigo: .indigo
    case .blue: .blue
    case .teal: .teal
    case .green: .green
    }
  }

  // Swift's Hasher changes between launches. Keep the same tag hue on every Mac.
  static func tag(_ name: String) -> Self {
    let hash = Organization.tagKey(name).precomposedStringWithCanonicalMapping.utf8.reduce(
      UInt32(2_166_136_261)
    ) {
      ($0 ^ UInt32($1)) &* 16_777_619
    }
    return allCases[Int(hash) % allCases.count]
  }

  static func moving(_ colors: [String: Self], from source: String, to destination: String)
    -> [String: Self]
  {
    var result: [String: Self] = [:]
    for (old, color) in colors {
      guard let path = Organization.movedFolder(old, from: source, to: destination) else {
        continue
      }
      if path == old || result[path] == nil { result[path] = color }
    }
    return result
  }
}

struct TagChip: View {
  let name: String
  var removable = false

  var body: some View {
    let tint = LibraryColor.tag(name).color
    HStack(spacing: 6) {
      Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
      Text(name).lineLimit(1).font(.callout.weight(.medium))
      if removable { Image(systemName: "xmark").font(.caption2.bold()).accessibilityHidden(true) }
    }
    .padding(.horizontal, 10).padding(.vertical, 5)
    .background(tint.opacity(0.13), in: Capsule())
    .overlay(Capsule().strokeBorder(tint.opacity(0.24)))
  }
}
