import XCTest

@testable import ChessCore

enum Fixtures {
  /// Scholar's mate in chess.com's PGN format (with clock comments and `1...` numbers).
  static let scholarsMate = """
    [Event "Live Chess"]
    [Site "Chess.com"]
    [Date "2026.12.01"]
    [White "Alice"]
    [Black "Bob"]
    [Result "1-0"]
    [ECO "C23"]
    [UTCDate "2026.12.01"]
    [UTCTime "16:00:00"]
    [WhiteElo "1234"]
    [BlackElo "1250"]
    [TimeControl "180+2"]
    [Termination "Alice won by checkmate"]
    [Link "https://www.chess.com/game/live/43735ca7-eda0-11f1-85e4-2495a101000f"]

    1. e4 {[%clk 0:02:59.9]} 1... e5 {[%clk 0:02:58.1]} 2. Bc4 {[%clk 0:03:00]} 2... Nc6 {[%clk 0:02:59]} \
    3. Qh5 {[%clk 0:02:58]} 3... Nf6 {[%clk 0:02:50]} 4. Qxf7# {[%clk 0:02:57]} 1-0
    """
}

final class PGNTests: XCTestCase {
  func testChessComStylePGN() throws {
    let games = PGNParser.parse(Fixtures.scholarsMate)
    XCTAssertEqual(games.count, 1)
    let game = try XCTUnwrap(games.first)
    XCTAssertNil(game.error)
    XCTAssertEqual(game.moves.count, 7)
    XCTAssertEqual(game.sans.last, "Qxf7#")
    XCTAssertEqual(game.result, "1-0")
    XCTAssertEqual(game.tags["White"], "Alice")
    XCTAssertEqual(game.clocks.count, 7)
    XCTAssertEqual(try XCTUnwrap(game.clocks[0]), 179.9, accuracy: 0.001)
    XCTAssertEqual(try XCTUnwrap(game.clocks[2]), 180, accuracy: 0.001)
    XCTAssertTrue(game.startsFromStandardPosition)
  }

  func testSkipsCommentsVariationsAndAnnotations() throws {
    let text = "1. e4 e5 (1... c5 2. Nf3 {Sicilian} (2. c3 d5)) 2. Nf3 $1 Nc6 {main line} 3. Bb5 a6!? *"
    let game = try XCTUnwrap(PGNParser.parse(text).first)
    XCTAssertNil(game.error)
    XCTAssertEqual(game.sans, ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6"])
    XCTAssertEqual(game.result, "*")
  }

  func testMultipleGamesWithWindowsLineEndings() {
    let text = "[White \"A\"]\r\n[Result \"1-0\"]\r\n\r\n1. e4 e5 1-0\r\n\r\n[White \"B\"]\r\n\r\n1. d4 d5 2. c4 0-1\r\n"
    let games = PGNParser.parse(text)
    XCTAssertEqual(games.count, 2)
    XCTAssertEqual(games.map { $0.tags["White"] }, ["A", "B"])
    XCTAssertEqual(games.map(\.moves.count), [2, 3])
    XCTAssertEqual(games.map(\.result), ["1-0", "0-1"])
  }

  func testMoveNumbersWithoutSpaces() throws {
    let game = try XCTUnwrap(PGNParser.parse("1.e4 e5 2.Nf3 Nc6 3.Bb5 1/2-1/2").first)
    XCTAssertEqual(game.moves.count, 5)
    XCTAssertEqual(game.result, "1/2-1/2")
  }

  func testFENTag() throws {
    let text = "[SetUp \"1\"]\n[FEN \"4k3/8/8/8/8/8/4P3/4K3 w - - 0 1\"]\n\n1. e4 Kd7 *"
    let game = try XCTUnwrap(PGNParser.parse(text).first)
    XCTAssertFalse(game.startsFromStandardPosition)
    XCTAssertEqual(game.moves.map(\.uci), ["e2e4", "e8d7"])
  }

  func testIllegalMoveKeepsEarlierMoves() throws {
    let game = try XCTUnwrap(PGNParser.parse("1. e4 e5 2. Ke3 Nc6 *").first)
    XCTAssertNotNil(game.error)
    XCTAssertEqual(game.moves.count, 2)
  }

  func testClockParsing() {
    XCTAssertEqual(PGNParser.clockSeconds(in: "[%clk 1:02:03.5]"), 3723.5)
    XCTAssertEqual(PGNParser.clockSeconds(in: " [%clk 0:00:09] "), 9)
    XCTAssertNil(PGNParser.clockSeconds(in: "just a comment"))
  }

  // MARK: SAN variants

  func testRankDisambiguationAndLongForms() throws {
    let position = try XCTUnwrap(ChessPosition(fen: "4k3/8/8/R7/8/8/8/R3K3 w - - 0 1"))
    XCTAssertEqual(position.move(fromSAN: "R1a3")?.uci, "a1a3")
    XCTAssertEqual(position.move(fromSAN: "R5a3")?.uci, "a5a3")
    XCTAssertNil(position.move(fromSAN: "Ra3"), "ambiguous without a hint")
    XCTAssertEqual(ChessPosition().move(fromSAN: "Ng1-f3")?.uci, "g1f3")
  }

  func testPromotionWithoutEqualsSign() throws {
    let position = try XCTUnwrap(ChessPosition(fen: "8/4P3/8/8/8/8/k7/4K3 w - - 0 1"))
    XCTAssertEqual(position.move(fromSAN: "e8Q")?.uci, "e7e8q")
    XCTAssertEqual(position.move(fromSAN: "e8=N")?.uci, "e7e8n")
    XCTAssertNil(position.move(fromSAN: "e8"), "promotion piece missing")
  }

  func testZeroCastling() throws {
    let position = try XCTUnwrap(ChessPosition(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"))
    XCTAssertEqual(position.move(fromSAN: "0-0")?.uci, "e1g1")
    XCTAssertEqual(position.move(fromSAN: "O-O-O")?.uci, "e1c1")
  }

  func testEnPassantSquareOnlyCountsWhenCapturable() throws {
    var position = ChessPosition()
    position.play(try XCTUnwrap(position.move(fromSAN: "e4")))
    XCTAssertTrue(position.positionKey.hasSuffix(" -"), position.positionKey)

    var capturable = try XCTUnwrap(ChessPosition(fen: "4k3/8/8/8/3p4/8/4P3/4K3 w - - 0 1"))
    capturable.play(try XCTUnwrap(capturable.move(fromSAN: "e4")))
    XCTAssertTrue(capturable.positionKey.hasSuffix(" e3"), capturable.positionKey)
  }

  // MARK: Game records

  func testGameRecordFromPGN() throws {
    let record = try XCTUnwrap(GameRecord.fromPGN(Fixtures.scholarsMate, book: nil).first)
    XCTAssertEqual(record.id, "43735ca7-eda0-11f1-85e4-2495a101000f")
    XCTAssertEqual(record.white, "Alice")
    XCTAssertEqual(record.whiteElo, 1234)
    XCTAssertEqual(record.timeClass, .blitz)
    XCTAssertEqual(record.termination, .checkmate)
    XCTAssertEqual(record.winner, .white)
    XCTAssertNil(record.startFEN)
    XCTAssertEqual(record.date, Date(timeIntervalSince1970: 1_796_140_800))
  }

  func testPastedGameIDIsStable() {
    let text = "[White \"A\"]\n[Black \"B\"]\n\n1. e4 e5 2. Nf3 *"
    let first = GameRecord.fromPGN(text, book: nil).first?.id
    XCTAssertNotNil(first)
    XCTAssertEqual(first, GameRecord.fromPGN(text, book: nil).first?.id)
    XCTAssertTrue(first?.hasPrefix("pgn-") ?? false)
  }

  func testTimeClasses() {
    XCTAssertEqual(TimeClass(timeControl: "60"), .bullet)
    XCTAssertEqual(TimeClass(timeControl: "120+1"), .bullet, "chess.com counts 2|1 as bullet")
    XCTAssertEqual(TimeClass(timeControl: "180"), .blitz)
    XCTAssertEqual(TimeClass(timeControl: "600"), .rapid)
    XCTAssertEqual(TimeClass(timeControl: "1/86400"), .daily)
    XCTAssertEqual(TimeClass(timeControl: nil), .unknown)
  }
}
