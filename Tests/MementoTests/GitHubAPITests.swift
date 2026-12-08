import Foundation
import XCTest

@testable import Memento

private let revision = String(repeating: "a", count: 40)
private let repository = GitHubRepository(
  id: 1, name: "Team/Notes", branch: "dev/a+b", isPrivate: true)
private let metadata =
  #"{"id":1,"full_name":"Team/Notes","default_branch":"dev/a+b","private":true}"#

// The synthetic bearer value selects an isolated scenario, so parallel tests share no mutable state.
private final class GitHubStub: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    do {
      let url = try XCTUnwrap(request.url)
      XCTAssertEqual(url.scheme, "https")
      guard url.host == "api.github.com" else {
        XCTFail("Followed a redirect")
        throw URLError(.badURL)
      }
      let scenario = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization"))
      let (status, body) = try reply(scenario, url)
      let response = try XCTUnwrap(
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
      if status == 301 {
        let target = try XCTUnwrap(URL(string: "https://redirect.invalid/"))
        client?.urlProtocol(
          self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
      }
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(body.utf8))
      client?.urlProtocolDidFinishLoading(self)
    } catch { client?.urlProtocol(self, didFailWithError: error) }
  }

  private func reply(_ scenario: String, _ url: URL) throws -> (Int, String) {
    let path = "/repos/team/notes"
    let file = path + "/contents/memento/snippets.json"
    if request.httpMethod == "PUT" {
      XCTAssertTrue(["Bearer create", "Bearer update", "Bearer conflict"].contains(scenario))
      XCTAssertEqual(url.path, file)
      let stream = try XCTUnwrap(request.httpBodyStream)
      stream.open()
      defer { stream.close() }
      let payload = try XCTUnwrap(
        try JSONSerialization.jsonObject(with: stream) as? [String: String])
      XCTAssertEqual(payload["content"], "W10=")
      XCTAssertEqual(payload["branch"], repository.branch)
      XCTAssertEqual(payload["sha"], scenario == "Bearer create" ? nil : revision)
      if scenario == "Bearer conflict" { return (409, "private detail") }
      return (scenario == "Bearer create" ? 201 : 200, "{}")
    }
    XCTAssertEqual(request.httpMethod, "GET")
    if url.path == path {
      switch scenario {
      case "Bearer visibility":
        return (200, metadata.replacingOccurrences(of: "true", with: "false"))
      case "Bearer identity": return (200, metadata.replacingOccurrences(of: ":1", with: ":2"))
      case "Bearer branch": return (200, metadata.replacingOccurrences(of: "dev/a+b", with: "main"))
      case "Bearer denied": return (401, "private detail")
      case "Bearer moved": return (301, "private detail")
      case "Bearer network":
        throw NSError(
          domain: "private detail", code: 1, userInfo: [NSLocalizedDescriptionKey: "private detail"]
        )
      default: return (200, metadata)
      }
    }
    if url.path == path + "/commits" {
      return scenario == "Bearer empty"
        ? (409, #"{"message":"Git Repository is empty."}"#) : (404, "")
    }
    if url.path == path + "/git/blobs/" + revision {
      XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github.raw+json")
      return (200, "[]")
    }
    XCTAssertEqual(url.query, "ref=dev%2Fa%2Bb")
    if url.path == path + "/contents" {
      return scenario == "Bearer missing" ? (200, "[]") : (404, "")
    }
    XCTAssertEqual(url.path, file)
    XCTAssertEqual(
      request.value(forHTTPHeaderField: "Accept"), "application/vnd.github.object+json")
    switch scenario {
    case "Bearer inline":
      return (200, #"{"type":"file","sha":"\#(revision)","encoding":"base64","content":"W1\n0="}"#)
    case "Bearer large":
      return (200, #"{"type":"file","sha":"\#(revision)","encoding":"none","content":""}"#)
    case "Bearer malformed":
      return (200, #"{"type":"file","sha":"\#(revision)","encoding":"base64","content":"W1!0="}"#)
    default: return (404, "")
    }
  }
}

@MainActor
final class GitHubAPITests: XCTestCase {
  private func api(_ scenario: String) throws -> GitHubAPI {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [GitHubStub.self]
    let session = URLSession(configuration: config)
    addTeardownBlock { session.invalidateAndCancel() }
    return try GitHubAPI(repository: "team/notes", token: scenario, session: session)
  }

  func testRejectsPathAndHeaderInjection() {
    for name in [
      "https://github.com/a/b", "a/b/c", "a/..", "a/b?ref=x", "a/b#x", "a/%2F", "/b", "a/",
      "a\\b/c", "a@b/c",
    ] {
      XCTAssertThrowsError(try GitHubAPI(repository: name, token: "test"))
    }
    XCTAssertThrowsError(try GitHubAPI(repository: "a/b", token: "test\r\nX: value"))
  }

  func testInlineAndLargeReadsReturnTheSameRevision() async throws {
    for scenario in ["inline", "large"] {
      let file = try await api(scenario).read(repository)
      XCTAssertEqual(file?.data, Data("[]".utf8))
      XCTAssertEqual(file?.sha, revision)
    }
  }

  func testOnlyConfirmedAbsenceAllowsCreation() async throws {
    for scenario in ["missing", "empty"] {
      let file = try await api(scenario).read(repository)
      XCTAssertNil(file)
    }
    for scenario in ["inaccessible", "malformed"] {
      do {
        _ = try await api(scenario).read(repository)
        XCTFail("Accepted \(scenario)")
      } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
    }
  }

  func testCreatesWithoutSHAAndUpdatesWithSHA() async throws {
    let info = try await api("create").repositoryInfo()
    XCTAssertEqual(info, repository)
    try await api("create").write(Data("[]".utf8), replacing: nil, in: info)
    try await api("update").write(Data("[]".utf8), replacing: revision, in: info)
  }

  func testRejectsChangedDestinationAndSanitizesFailures() async throws {
    for scenario in ["visibility", "identity", "branch", "denied", "moved", "network", "conflict"] {
      do {
        try await api(scenario).write(Data("[]".utf8), replacing: revision, in: repository)
        XCTFail("Accepted \(scenario)")
      } catch {
        XCTAssertFalse(error.localizedDescription.contains("private detail"))
        XCTAssertFalse(error.localizedDescription.contains("Bearer"))
      }
    }
  }
}
