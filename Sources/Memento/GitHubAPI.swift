import Foundation

struct GitHubRepository: Codable, Equatable, Sendable {
  let id: Int
  let name: String
  let branch: String
  let isPrivate: Bool

  enum CodingKeys: String, CodingKey {
    case id
    case name = "full_name"
    case branch = "default_branch"
    case isPrivate = "private"
  }
}

struct GitHubFile: Sendable {
  let data: Data
  let sha: String
}

struct GitHubAPI: Sendable {
  private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }

  private static let transport: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForResource = 90
    return URLSession(configuration: configuration)
  }()

  private let repository: String
  private let token: String
  private let session: URLSession
  private let file = "/contents/memento/snippets.json"

  init(repository: String, token: String, session: URLSession = Self.transport) throws {
    let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
    let letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    guard parts.count == 2, (1...39).contains(parts[0].count),
      parts[0].first != "-", parts[0].last != "-",
      parts[0].allSatisfy({ (letters + "-_").contains($0) }),
      (1...100).contains(parts[1].count), parts[1] != ".", parts[1] != "..",
      parts[1].allSatisfy({ (letters + "-_.").contains($0) })
    else { throw Failure("Enter the GitHub repository as owner/repository.") }
    guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
      throw Failure("Enter a GitHub access token without spaces or line breaks.")
    }
    self.repository = repository
    self.token = token
    self.session = session
  }

  func repositoryInfo() async throws -> GitHubRepository {
    let response = try await request("")
    let repo: GitHubRepository = try decode(response.data)
    guard repo.id > 0, repo.name.lowercased() == repository.lowercased(), !repo.branch.isEmpty
    else { throw Failure("Check the repository name and default branch on GitHub.") }
    return repo
  }

  func read(_ repo: GitHubRepository) async throws -> GitHubFile? {
    struct Contents: Decodable {
      let type: String
      let sha: String
      let encoding: String
      let content: String
    }
    let response = try await request(file, branch: repo.branch, allow: [404, 409])
    if response.status != 200 {
      // GitHub also hides inaccessible repositories and refs behind a 404.
      let root = try await request("/contents", branch: repo.branch, allow: [404, 409])
      if root.status == 200 && response.status == 404,
        (try? JSONSerialization.jsonObject(with: root.data)) is [Any]
      {
        return nil
      }
      struct Message: Decodable { let message: String }
      let commits = try await request("/commits?per_page=1", allow: [409])
      if commits.status == 409,
        (try? JSONDecoder().decode(Message.self, from: commits.data))?.message
          .lowercased().hasPrefix("git repository is empty") == true
      {
        return nil
      }
      throw Failure("Check the default branch and the token’s Contents access on GitHub.")
    }
    let item: Contents = try decode(response.data)
    guard item.type == "file", Self.validSHA(item.sha) else {
      throw Failure("Expected a regular file at memento/snippets.json.")
    }
    let data: Data
    switch item.encoding {
    case "base64":
      guard let decoded = Data(base64Encoded: item.content.filter { !$0.isNewline }) else {
        throw Failure("GitHub returned invalid file contents. Try syncing again.")
      }
      data = decoded
    case "none":
      // Large files omit inline content. Fetch this exact revision, even if the branch moves.
      data = try await request("/git/blobs/\(item.sha)", raw: true).data
    default:
      throw Failure("GitHub returned an unsupported file encoding.")
    }
    return GitHubFile(data: data, sha: item.sha)
  }

  func write(_ data: Data, replacing sha: String?, in repo: GitHubRepository) async throws {
    guard data.count <= 100_000_000 else {
      throw Failure("The library exceeds GitHub’s 100 MB file limit.")
    }
    if let sha, !Self.validSHA(sha) {
      throw Failure("Read the latest GitHub revision before syncing.")
    }
    var payload = [
      "message": "Sync Memento snippets", "branch": repo.branch,
      "content": data.base64EncodedString(),
    ]
    payload["sha"] = sha
    let body = try JSONEncoder().encode(payload)
    guard try await repositoryInfo() == repo else {
      throw Failure(
        "The repository, visibility or default branch changed. Review it before syncing.")
    }
    _ = try await request(file, body: body)
  }

  private static func validSHA(_ sha: String) -> Bool {
    sha.count == 40 && sha.allSatisfy(\.isHexDigit)
  }

  private func decode<T: Decodable>(_ data: Data) throws -> T {
    guard let value = try? JSONDecoder().decode(T.self, from: data) else {
      throw Failure("Unexpected GitHub response. Check the repository and memento/snippets.json.")
    }
    return value
  }

  private func request(
    _ path: String, branch: String? = nil, body: Data? = nil, raw: Bool = false,
    allow: Set<Int> = []
  ) async throws -> (data: Data, status: Int) {
    var url = "https://api.github.com/repos/\(repository)\(path)"
    if let branch {
      guard let ref = branch.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
        throw Failure("Invalid GitHub branch name.")
      }
      url += "?ref=\(ref)"
    }
    guard let destination = URL(string: url) else { throw Failure("Invalid GitHub repository.") }
    var request = URLRequest(url: destination)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("Memento", forHTTPHeaderField: "User-Agent")
    request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
    let media = raw ? ".raw" : (path == file && body == nil ? ".object" : "")
    request.setValue("application/vnd.github" + media + "+json", forHTTPHeaderField: "Accept")
    if let body {
      request.httpMethod = "PUT"
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request, delegate: NoRedirect())
    } catch {
      try Task.checkCancellation()
      throw Failure("Couldn’t reach GitHub. Check your connection and sync again.")
    }
    guard let status = (response as? HTTPURLResponse)?.statusCode else {
      throw Failure("Unexpected response from GitHub.")
    }
    // Never surface response bodies or underlying network errors. Either can contain private data.
    if allow.contains(status) || status == 200 || (body != nil && status == 201) {
      return (data, status)
    }
    switch status {
    case 300..<400:
      throw Failure("GitHub redirected the request. Check the current repository name.")
    case 401: throw Failure("GitHub rejected the token. Check its value and expiration.")
    case 403, 429:
      throw Failure(
        "GitHub denied access or limited requests. Check Contents permissions and try again later.")
    case 404:
      throw Failure(
        "GitHub couldn’t find the repository, branch or file. Check the name and token access.")
    case 409, 422:
      throw Failure(
        "GitHub rejected the update. Sync again and check branch protections if it persists.")
    default: throw Failure("GitHub returned HTTP \(status). Check the repository and retry.")
    }
  }
}
