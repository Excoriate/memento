import Foundation
import XCTest

@testable import MementoCore

final class AgentInstallationTests: XCTestCase {
  func testRepeatInstallAndReplacementKeepLinksCurrentWithoutClobbering() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let setup = AgentInstallation(contents: home.appending(path: "App With Spaces.app/Contents"))
    try fm.createDirectory(
      at: setup.executable.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.createDirectory(at: setup.skill, withIntermediateDirectories: true)
    try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: setup.executable)
    let skill = setup.skill.appending(path: "SKILL.md")
    try Data("first".utf8).write(to: skill)
    let occupied = home.appending(path: ".omp/agent/skills/memento")
    try fm.createDirectory(
      at: occupied.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("mine".utf8).write(to: occupied)
    XCTAssertThrowsError(try setup.install(.all, home: home))
    XCTAssertEqual(try Data(contentsOf: occupied), Data("mine".utf8))
    XCTAssertFalse(fm.fileExists(atPath: home.appending(path: ".local/bin/memento").path))
    try fm.removeItem(at: occupied)
    let paths = try setup.install(.all, home: home)
    XCTAssertEqual(paths.count, 5)
    XCTAssertEqual(try setup.install(.all, home: home), paths)
    try fm.removeItem(at: skill)
    XCTAssertEqual(setup.links(.pi, home: home).last?.status, "broken")
    try Data("updated".utf8).write(to: skill, options: .atomic)
    for path in paths.dropFirst() {
      XCTAssertEqual(
        try Data(contentsOf: URL(fileURLWithPath: path).appending(path: "SKILL.md")),
        Data("updated".utf8))
    }
    XCTAssertTrue(fm.isExecutableFile(atPath: paths[0]))
    XCTAssertEqual(try setup.remove(.pi, home: home).count, 1)
    XCTAssertTrue(fm.isExecutableFile(atPath: paths[0]))
    try fm.removeItem(at: occupied)
    try Data("other".utf8).write(to: occupied)
    XCTAssertEqual(try setup.remove(.all, home: home).count, 3)
    XCTAssertEqual(try Data(contentsOf: occupied), Data("other".utf8))
    XCTAssertTrue(try setup.remove(.all, home: home).isEmpty)
  }
}
