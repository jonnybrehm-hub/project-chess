import XCTest

@testable import ChessCore

/// Node counts from https://www.chessprogramming.org/Perft_Results
final class PerftTests: XCTestCase {
  private func assertPerft(_ fen: String, _ expected: [Int], file: StaticString = #filePath, line: UInt = #line) {
    guard let position = ChessPosition(fen: fen) else {
      return XCTFail("Invalid FEN \(fen)", file: file, line: line)
    }
    for (index, nodes) in expected.enumerated() {
      XCTAssertEqual(position.perft(index + 1), nodes, "depth \(index + 1) of \(fen)", file: file, line: line)
    }
  }

  func testStartPosition() {
    assertPerft(ChessPosition.startFEN, [20, 400, 8902])
  }

  func testKiwipete() {
    // Castling, pins, en passant, promotions.
    assertPerft("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", [48, 2039, 97862])
  }

  func testPosition3() {
    // En passant discovered checks along the rank.
    assertPerft("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", [14, 191, 2812, 43238])
  }

  func testPosition4() {
    assertPerft("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", [6, 264, 9467])
  }

  func testPosition5() {
    assertPerft("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", [44, 1486, 62379])
  }

  func testPosition6() {
    assertPerft("r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", [46, 2079, 89890])
  }
}
