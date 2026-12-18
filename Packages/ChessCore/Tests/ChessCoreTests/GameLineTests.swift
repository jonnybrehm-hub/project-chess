import XCTest

@testable import ChessCore

final class GameLineTests: XCTestCase {
  private func uci(_ s: String) -> ChessMove { ChessMove(uci: s)! }

  func testBrowsingAndTruncation() {
    var line = GameLine()
    line.play(uci("e2e4"))
    line.play(uci("e7e5"))
    line.play(uci("g1f3"))
    XCTAssertEqual(line.moves.count, 3)

    line.goBack()
    XCTAssertEqual(line.currentIndex, 2)
    XCTAssertEqual(line.lastMove?.san, "e5")

    // Same move as the existing continuation keeps the line.
    line.play(uci("g1f3"))
    XCTAssertEqual(line.moves.count, 3)

    // A different move replaces the rest.
    line.goBack()
    line.goBack()
    line.play(uci("c7c5"))
    XCTAssertEqual(line.moves.map(\.san), ["e4", "c5"])
    XCTAssertFalse(line.canGoForward)

    line.goToStart()
    XCTAssertEqual(line.currentPosition, ChessPosition())
    line.goToEnd()
    XCTAssertEqual(line.currentIndex, 2)
  }

  func testIllegalMoveIsRejected() {
    var line = GameLine()
    XCTAssertNil(line.play(uci("e2e5")))
    XCTAssertTrue(line.moves.isEmpty)
  }

  func testThreefoldRepetition() {
    var line = GameLine()
    for move in ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"] {
      line.play(uci(move))
    }
    XCTAssertEqual(line.status, .threefoldRepetition)
    line.goBack()
    XCTAssertEqual(line.status, .ongoing)
  }
}
