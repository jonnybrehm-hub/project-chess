import XCTest

@testable import ChessCore

final class ChessPositionTests: XCTestCase {
  private func play(_ sans: [String], from position: ChessPosition = ChessPosition()) -> (ChessPosition, [PlayedMove]) {
    var p = position
    var played: [PlayedMove] = []
    for san in sans {
      guard let move = p.move(fromSAN: san), let result = p.play(move) else {
        XCTFail("Could not play \(san) in \(p.fen)")
        break
      }
      played.append(result)
    }
    return (p, played)
  }

  // MARK: FEN

  func testStartFENRoundTrip() {
    XCTAssertEqual(ChessPosition().fen, ChessPosition.startFEN)
    XCTAssertEqual(ChessPosition(fen: ChessPosition.startFEN)?.fen, ChessPosition.startFEN)
  }

  func testRejectsInvalidFEN() {
    XCTAssertNil(ChessPosition(fen: "not a fen"))
    XCTAssertNil(ChessPosition(fen: "8/8/8/8/8/8/8/8 w - - 0 1"), "no kings")
  }

  // MARK: SAN

  func testSANOfOpeningMoves() {
    let (_, moves) = play(["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Bxc6", "dxc6", "O-O"])
    XCTAssertEqual(moves.map(\.san), ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Bxc6", "dxc6", "O-O"])
    XCTAssertTrue(moves.last!.isCastle)
    XCTAssertEqual(moves[6].captured, ColoredPiece(.knight, .black))
  }

  func testDisambiguation() {
    let position = ChessPosition(fen: "4k3/8/8/8/8/8/8/1N2KN2 w - - 0 1")!
    var p = position
    let played = p.play(ChessMove(uci: "b1d2")!)
    XCTAssertEqual(played?.san, "Nbd2")
  }

  func testPromotionWithCheck() {
    var p = ChessPosition(fen: "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1")!
    XCTAssertTrue(p.isPromotion(from: Square("b7")!, to: Square("b8")!))
    XCTAssertNil(p.playing(ChessMove(uci: "b7b8")!), "promotion piece required")
    let played = p.play(ChessMove(uci: "b7b8q")!)
    XCTAssertEqual(played?.san, "b8=Q+")
    XCTAssertEqual(p.piece(at: Square("b8")!), ColoredPiece(.queen, .white))
  }

  func testEnPassant() {
    let (p, moves) = play(["e4", "a6", "e5", "d5", "exd6"])
    XCTAssertEqual(moves.last?.captured, ColoredPiece(.pawn, .black))
    XCTAssertNil(p.piece(at: Square("d5")!))
  }

  func testCannotMoveOpponentsPieces() {
    var p = ChessPosition()
    XCTAssertNil(p.play(ChessMove(uci: "e7e5")!))
    XCTAssertTrue(p.legalDestinations(from: Square("e7")!).isEmpty)
  }

  func testGermanNotation() {
    XCTAssertEqual(SANFormatter.format("Nf3", style: .german), "Sf3")
    XCTAssertEqual(SANFormatter.format("Bxc6+", style: .german), "Lxc6+")
    XCTAssertEqual(SANFormatter.format("Qd1", style: .german), "Dd1")
    XCTAssertEqual(SANFormatter.format("Rae1", style: .german), "Tae1")
    XCTAssertEqual(SANFormatter.format("b8=Q#", style: .german), "b8=D#")
    XCTAssertEqual(SANFormatter.format("O-O-O", style: .german), "O-O-O")
    XCTAssertEqual(SANFormatter.format("Kxb2", style: .german), "Kxb2")
    XCTAssertEqual(SANFormatter.format("Nf3", style: .english), "Nf3")
  }

  // MARK: UCI

  func testUCIParsing() {
    XCTAssertEqual(ChessMove(uci: "e7e8q"), ChessMove(from: Square("e7")!, to: Square("e8")!, promotion: .queen))
    XCTAssertEqual(ChessMove(uci: "g1f3")?.uci, "g1f3")
    XCTAssertNil(ChessMove(uci: "e9e4"))
    XCTAssertNil(ChessMove(uci: "e7e8x"))
  }

  func testSANLineFromEnginePV() {
    let line = ChessPosition().sanLine(uciMoves: ["e2e4", "c7c5", "g1f3", "d7d6", "zzzz", "b1c3"])
    XCTAssertEqual(line, ["e4", "c5", "Nf3", "d6"])
  }

  // MARK: Status

  func testCheckDetectedForFENPosition() {
    let p = ChessPosition(fen: "4k3/8/8/8/8/8/4q3/4K3 w - - 0 1")!
    XCTAssertTrue(p.isInCheck)
    XCTAssertEqual(p.status, .ongoing)
  }

  func testFoolsMate() {
    let (p, moves) = play(["f3", "e5", "g4", "Qh4#"])
    XCTAssertEqual(moves.last?.san, "Qh4#")
    XCTAssertTrue(moves.last!.isCheckmate)
    XCTAssertEqual(p.status, .checkmate(winner: .black))
  }

  func testStalemate() {
    let p = ChessPosition(fen: "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")!
    XCTAssertFalse(p.isInCheck)
    XCTAssertEqual(p.status, .stalemate)
  }

  func testInsufficientMaterial() {
    XCTAssertEqual(ChessPosition(fen: "8/8/8/4k3/8/8/2B5/4K3 w - - 0 1")!.status, .insufficientMaterial)
  }

  func testPinnedPieceStillGivesCheck() {
    // The black bishop on b4 is pinned to its king by the rook on b1, but still checks e1.
    let p = ChessPosition(fen: "1k6/8/8/8/1b6/8/8/1R2K3 w - - 0 1")!
    XCTAssertTrue(p.isInCheck)
  }
}
