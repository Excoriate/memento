import Foundation
import MementoCore
import XCTest

@testable import Memento

@MainActor
final class PickerTests: XCTestCase {
  func testImmediateSelectionUsesLatestQueryAndClampsAtBothEnds() async {
    let rows = ["Build", "Review", "Release"].map { Snippet(title: $0, body: "") }
    let picker = PickerState()
    picker.move(-1, in: rows)
    XCTAssertEqual(picker.index(in: rows), 0)
    for _ in 0..<4 { picker.move(1, in: rows) }
    XCTAssertEqual(picker.index(in: rows), 2)
    picker.move(-1, in: rows)
    XCTAssertEqual(picker.index(in: rows.reversed()), 1)
    XCTAssertEqual(picker.index(in: [rows[1], rows[0]]), 0)
    picker.query = "re"
    let matches = Search.results(rows, query: picker.query)
    XCTAssertEqual(matches.count, 2)
    picker.move(1, in: matches)
    picker.query = "re"
    XCTAssertEqual(picker.index(in: matches), 1)
    picker.query = "r"
    XCTAssertEqual(picker.index(in: Search.results(rows, query: picker.query)), 0)
    picker.query = "impossible"
    let empty = Search.results(rows, query: picker.query)
    picker.move(1, in: empty)
    XCTAssertNil(picker.index(in: empty))
    picker.query = ""
    XCTAssertEqual(picker.index(in: rows), 0)
  }

  func testSelectionAcrossOrderedSubsets() async {
    let items = ["A", "B", "C"].map { Snippet(title: $0, body: "") }
    // Every ordered subset of three distinct rows, including no matches.
    let orders = [
      [], [0], [1], [2], [0, 1], [0, 2], [1, 0], [1, 2], [2, 0], [2, 1],
      [0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0],
    ]
    XCTAssertEqual(Set(orders).count, 16)
    // Expected destinations by list length and starting position, including both edges.
    let up = [[], [0], [0, 0], [0, 0, 1]]
    let down = [[], [0], [1, 1], [1, 2, 2]]
    let choices: [Int?] = [nil, 0, 1, 2, 3]
    let stale = UUID()
    for order in orders {
      let rows = order.map { items[$0] }
      for choice in choices {
        let start = choice.flatMap { order.firstIndex(of: $0) } ?? order.indices.first
        for step in [-1, 1] {
          let picker = PickerState()
          picker.query = "old"
          picker.selected = choice.map { $0 == 3 ? stale : items[$0].id }
          let scenario = "order \(order), selection \(String(describing: choice)), step \(step)"
          XCTAssertEqual(picker.index(in: rows), start, scenario)
          picker.move(step, in: rows)
          let end = start.map { (step < 0 ? up : down)[order.count][$0] }
          XCTAssertEqual(picker.index(in: rows), end, scenario)
          picker.query = "old"
          XCTAssertEqual(picker.index(in: rows), end, "Repeated query, \(scenario)")
          picker.query = "new"
          XCTAssertEqual(picker.index(in: rows), order.indices.first, "Changed query, \(scenario)")
        }
      }
    }
  }

  func testUnmodifiedShortcutIsRejectedBeforeRegistration() async throws {
    let data = Data(#"{"code":49,"modifiers":0,"key":"Space"}"#.utf8)
    let shortcut = try JSONDecoder().decode(Shortcut.self, from: data)
    XCTAssertThrowsError(try HotKey().register(shortcut) {})
  }
}
