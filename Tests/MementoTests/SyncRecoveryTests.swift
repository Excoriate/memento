import CryptoKit
import Foundation
import MementoCore
import XCTest

@testable import Memento

// Each synthetic bearer value names a separate disposable repository.
private final class RecoveryTransport: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    do {
      let url = try XCTUnwrap(request.url)
      let bearer = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization"))
      let id = try XCTUnwrap(UUID(uuidString: String(bearer.dropFirst(7))))
      let directory = FileManager.default.temporaryDirectory.appending(path: id.uuidString)
      let file = directory.appending(path: "remote")
      var response = Data(
        #"{"id":1,"full_name":"team/notes","default_branch":"main","private":true}"#.utf8)
      if url.path.hasSuffix("/contents/memento/snippets.json") {
        let bytes = try Data(contentsOf: file)
        // Git identifies blobs by content. A full revert restores the original blob SHA.
        let sha = Insecure.SHA1.hash(data: Data("blob \(bytes.count)\0".utf8) + bytes)
          .map { String(format: "%02x", $0) }.joined()
        if request.httpMethod == "PUT" {
          let stream = try XCTUnwrap(request.httpBodyStream)
          stream.open()
          defer { stream.close() }
          let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: String])
          XCTAssertEqual(body["sha"], sha)
          let upload = try XCTUnwrap(Data(base64Encoded: body["content"] ?? ""))
          try upload.write(to: file)
          if FileManager.default.fileExists(atPath: directory.appending(path: "lose-response").path)
          {
            throw URLError(.networkConnectionLost)
          }
          response = Data("{}".utf8)
        } else {
          response = try JSONEncoder().encode([
            "type": "file", "encoding": "base64", "sha": sha,
            "content": bytes.base64EncodedString(),
          ])
        }
      } else {
        XCTAssertEqual(url.path, "/repos/team/notes")
      }
      let reply = try XCTUnwrap(
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: response)
      client?.urlProtocolDidFinishLoading(self)
    } catch { client?.urlProtocol(self, didFailWithError: error) }
  }
}

@MainActor
final class SyncRecoveryTests: XCTestCase {
  private func fixture(_ items: [Snippet]) throws -> (URL, Library, GitHubSync, GitHubAPI) {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "library")
    try SnippetFile(url: file).save(items)
    try SnippetFile.encode(items).write(to: directory.appending(path: "remote"))
    let library = Library(url: file)
    let sync = GitHubSync(library: library, directory: directory)
    try sync.configure(GitHubRepository(id: 1, name: "team/notes", branch: "main", isPrivate: true))
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [RecoveryTransport.self]
    let session = URLSession(configuration: config)
    addTeardownBlock { session.invalidateAndCancel() }
    let api = try GitHubAPI(
      repository: "team/notes", token: directory.lastPathComponent, session: session)
    sync.setAutomatic(true)
    XCTAssertTrue(sync.automatic)
    return (directory, library, sync, api)
  }

  func testFolderOnlySyncSurvivesRestartAndRequiresReviewForRemoval() async throws {
    let (directory, library, sync, api) = try fixture([])
    XCTAssertTrue(library.createFolder("Local"))
    let remote = directory.appending(path: "remote")
    try SnippetFile.encode([], folders: ["Remote"]).write(to: remote)
    try await sync.exchange(using: api, background: true)
    XCTAssertEqual(library.folders, ["Local", "Remote"])
    XCTAssertEqual(try SnippetFile.decodeLibrary(Data(contentsOf: remote)).folders, library.folders)
    let reopened = GitHubSync(library: library, directory: directory)
    let changed = try SnippetFile.encode([], folders: ["Remote"])
    try changed.write(to: remote)
    do {
      try await reopened.exchange(using: api, background: true)
      XCTFail("Folder removal bypassed review")
    } catch { XCTAssertTrue(error.localizedDescription.contains("Deletions")) }
    XCTAssertEqual(try Data(contentsOf: remote), changed)
    XCTAssertEqual(library.folders, ["Local", "Remote"])
  }

  func testLostFolderOnlyUploadCannotOverwriteRemoteRevert() async throws {
    let (directory, library, sync, api) = try fixture([])
    let remote = directory.appending(path: "remote")
    let before = try Data(contentsOf: remote)
    XCTAssertTrue(library.createFolder("Keep"))
    let interrupt = directory.appending(path: "lose-response")
    try Data().write(to: interrupt)
    do {
      try await sync.exchange(using: api, background: true)
      XCTFail("The response was lost")
    } catch { XCTAssertTrue(error.localizedDescription.contains("GitHub")) }
    XCTAssertEqual(try SnippetFile.decodeLibrary(Data(contentsOf: remote)).folders, ["Keep"])
    try FileManager.default.removeItem(at: interrupt)
    try before.write(to: remote)
    let reopened = GitHubSync(library: library, directory: directory)
    do {
      try await reopened.exchange(using: api, background: true)
      XCTFail("A folder-only divergence bypassed interrupted upload review")
    } catch { XCTAssertTrue(error.localizedDescription.contains("interrupted")) }
    XCTAssertEqual(try Data(contentsOf: remote), before)
    XCTAssertEqual(library.folders, ["Keep"])
  }

  func testLostResponseThenExactRemoteRevertRequiresReviewAfterRestart() async throws {
    let original = Snippet(title: "Note", body: "unchanged")
    let (directory, library, sync, api) = try fixture([original])
    let remote = directory.appending(path: "remote")
    let before = try Data(contentsOf: remote)
    try await sync.exchange(using: api, background: true)
    var edit = original
    edit.note = "Removed on the other Mac"
    XCTAssertTrue(library.store([edit]))
    let interrupt = directory.appending(path: "lose-response")
    try Data().write(to: interrupt)
    do {
      try await sync.exchange(using: api, background: true)
      XCTFail("The response was lost")
    } catch { XCTAssertTrue(error.localizedDescription.contains("GitHub")) }
    XCTAssertEqual(try SnippetFile.decode(Data(contentsOf: remote)), [edit])
    try FileManager.default.removeItem(at: interrupt)
    try before.write(to: remote)
    let reopened = GitHubSync(library: library, directory: directory)
    do {
      try await reopened.exchange(using: api, background: true)
      XCTFail("A background retry published over a deliberate revert")
    } catch { XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("review")) }
    XCTAssertEqual(try Data(contentsOf: remote), before)
    XCTAssertEqual(library.items, [edit])
  }

  func testStaleConnectionCannotRestoreAutomaticSyncOrPublish() async throws {
    let (directory, library, sync, api) = try fixture([])
    let other = GitHubSync(library: library, directory: directory)
    other.setAutomatic(false)
    XCTAssertFalse(other.automatic)
    XCTAssertTrue(library.store([Snippet(title: "Local", body: "Keep here")]))
    do {
      try await sync.exchange(using: api, background: true)
      XCTFail("Stale settings were accepted")
    } catch { XCTAssertTrue(error.localizedDescription.contains("settings")) }
    XCTAssertFalse(GitHubSync(library: library, directory: directory).automatic)
    XCTAssertEqual(
      try SnippetFile.decode(Data(contentsOf: directory.appending(path: "remote"))), [])
  }

  func testConcurrentEditsSurviveOnDiskAndInUpload() async throws {
    let original = Snippet(title: "Note", body: "base")
    let (directory, library, sync, api) = try fixture([original])
    try await sync.exchange(using: api, background: true)
    var local = original
    var other = original
    local.body = "local"
    other.body = "remote"
    XCTAssertTrue(library.store([local]))
    let remote = directory.appending(path: "remote")
    try SnippetFile.encode([other]).write(to: remote)
    try await sync.exchange(using: api, background: true)
    let saved = try XCTUnwrap(SnippetFile(url: directory.appending(path: "library")).load())
    XCTAssertEqual(saved.map(\.body).sorted(), ["local", "remote"])
    XCTAssertEqual(Set(saved.map(\.id)).count, 2)
    XCTAssertEqual(try SnippetFile.decode(Data(contentsOf: remote)), saved)
  }
}
