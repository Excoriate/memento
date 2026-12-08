import Foundation

public struct Snippet: Identifiable, Codable, Hashable, Sendable {
  public struct Revision: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let replacedAt: Date
    public let body: String
  }

  // Optional on disk so libraries created before version history still decode.
  private var previousBodies: [Revision]?
  static let historyLimit = 10
  public var history: [Revision] { previousBodies ?? [] }

  public mutating func recordEdit(from previous: Snippet, at date: Date = .now) {
    guard id == previous.id else { return }
    previousBodies = previous.previousBodies
    // Swift String equality folds canonically equivalent spellings. Code needs exact bytes.
    guard !body.utf8.elementsEqual(previous.body.utf8) else { return }
    let prior = Revision(id: UUID(), replacedAt: date, body: previous.body)
    let older = previous.history.filter {
      !$0.body.utf8.elementsEqual(body.utf8) && !$0.body.utf8.elementsEqual(previous.body.utf8)
    }
    previousBodies = [prior] + older.prefix(Self.historyLimit - 1)
  }

  public enum Icon: String, Codable, CaseIterable, Sendable {
    case prompt, review, debug, terminal, writing, code, database, test, idea, docs
  }
  public var icon: Icon?
  public private(set) var id: UUID

  public func identified(by id: UUID) -> Self {
    var copy = self
    copy.id = id
    return copy
  }
  public var title: String
  public var body: String
  public var note: String?
  public var tags: [String]
  public var folder: String?
  public var fileExtension: String?
  public var displayTitle: String {
    guard let fileExtension, !fileExtension.isEmpty else { return title }
    return title + "." + fileExtension
  }
  public var pinned: Bool

  public init(
    id: UUID = UUID(), title: String, body: String,
    tags: [String] = [], pinned: Bool = false, icon: Icon? = nil, folder: String? = nil,
    fileExtension: String? = nil, note: String? = nil
  ) {
    self.note = note
    self.folder = folder.flatMap(Organization.folder)
    self.fileExtension = fileExtension
    self.icon = icon
    self.id = id
    self.title = title
    self.body = body
    self.tags = tags
    self.pinned = pinned
  }
}
