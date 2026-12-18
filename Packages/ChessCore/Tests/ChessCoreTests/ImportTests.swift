import XCTest

@testable import ChessCore

final class ChessComTests: XCTestCase {
  private func archive(_ games: [[String: Any]]) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["games": games])
  }

  private func game(uuid: String, rules: String = "chess", blackResult: String = "checkmated") -> [String: Any] {
    [
      "url": "https://www.chess.com/game/live/1",
      "pgn": Fixtures.scholarsMate,
      "time_control": "180+2",
      "end_time": 1_796_141_297,
      "rated": true,
      "uuid": uuid,
      "time_class": "blitz",
      "rules": rules,
      "white": ["username": "Alice", "rating": 1240, "result": "win"],
      "black": ["username": "Bob", "rating": 1260, "result": blackResult],
    ]
  }

  func testDecodesStandardGamesAndSkipsOthers() throws {
    let data = try archive([
      game(uuid: "u-1"),
      game(uuid: "u-2", rules: "chess960"),
      game(uuid: "u-3", blackResult: "aborted"),
    ])
    let records = try ChessCom.games(fromArchive: data, book: nil)
    XCTAssertEqual(records.map(\.id), ["u-1"])
    let record = try XCTUnwrap(records.first)
    XCTAssertEqual(record.source, .chessCom)
    XCTAssertEqual(record.whiteElo, 1240, "API rating wins over the PGN tag")
    XCTAssertEqual(record.black, "Bob")
    XCTAssertEqual(record.termination, .checkmate)
    XCTAssertEqual(record.timeClass, .blitz)
    XCTAssertEqual(record.date, Date(timeIntervalSince1970: 1_796_141_297))
    XCTAssertEqual(record.moves.count, 7)
  }

  func testDrawCodes() throws {
    var draw = game(uuid: "u-4")
    draw["white"] = ["username": "Alice", "rating": 1240, "result": "repetition"]
    draw["black"] = ["username": "Bob", "rating": 1260, "result": "repetition"]
    let record = try XCTUnwrap(ChessCom.games(fromArchive: archive([draw]), book: nil).first)
    XCTAssertEqual(record.termination, .repetition)
  }

  func testArchiveList() throws {
    let data = Data(#"{"archives":["https://api.chess.com/pub/player/x/games/2026/11","https://api.chess.com/pub/player/x/games/2026/12"]}"#.utf8)
    let urls = try ChessCom.archiveURLs(from: data)
    XCTAssertEqual(urls.map(\.lastPathComponent), ["11", "12"])
  }

  func testUsernameValidation() {
    XCTAssertEqual(
      ChessCom.archivesURL(username: " Some_User ")?.absoluteString,
      "https://api.chess.com/pub/player/some_user/games/archives")
    XCTAssertNil(ChessCom.archivesURL(username: "two words"))
    XCTAssertNil(ChessCom.archivesURL(username: ""))
  }
}

final class OpeningBookTests: XCTestCase {
  private let sample = """
    eco\tname\tpgn
    B00\tKing's Pawn Game\t1. e4
    C20\tKing's Pawn Game: Open\t1. e4 e5
    C40\tKing's Knight Opening\t1. e4 e5 2. Nf3
    C50\tItalian Game\t1. e4 e5 2. Nf3 Nc6 3. Bc4
    C60\tRuy Lopez\t1. e4 e5 2. Nf3 Nc6 3. Bb5
    """

  private func moves(_ sans: [String]) -> [ChessMove] {
    var position = ChessPosition()
    return sans.map { san in
      let move = position.move(fromSAN: san)!
      position.play(move)
      return move
    }
  }

  func testNamesAndBookDepth() {
    let book = OpeningBook(tsv: sample)
    XCTAssertEqual(book.count, 5)
    XCTAssertEqual(book.unreadableLines, 0)

    let ruy = book.match(start: ChessPosition(), moves: moves(["e4", "e5", "Nf3", "Nc6", "Bb5", "a6"]))
    XCTAssertEqual(ruy.bookPlies, 5)
    XCTAssertEqual(ruy.opening?.name, "Ruy Lopez")
    XCTAssertEqual(ruy.opening?.family, "Ruy Lopez")

    // 2...Nc6 is a book position without a name of its own.
    let early = book.match(start: ChessPosition(), moves: moves(["e4", "e5", "Nf3", "Nc6", "d4"]))
    XCTAssertEqual(early.bookPlies, 4)
    XCTAssertEqual(early.opening?.name, "King's Knight Opening")
  }

  func testTranspositionIsRecognised() {
    let book = OpeningBook(tsv: sample)
    var position = ChessPosition()
    for move in moves(["Nf3", "e5", "e4"]) { position.play(move) }
    XCTAssertTrue(book.contains(position))
    XCTAssertEqual(book.opening(at: position)?.eco, "C40")
  }

  func testFamilyName() {
    XCTAssertEqual(Opening(eco: "B20", name: "Sicilian Defense: Alapin Variation").family, "Sicilian Defense")
  }

  /// Every line of the bundled lichess dataset must be readable by our SAN parser.
  func testBundledOpeningFile() throws {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("../../../../App/Resources/Openings/openings.tsv")
      .standardized
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      throw XCTSkip("openings.tsv not found at \(url.path)")
    }
    let book = OpeningBook(tsv: text)
    XCTAssertEqual(book.unreadableLines, 0)
    XCTAssertGreaterThan(book.count, 3000)
    var position = ChessPosition()
    for move in moves(["e4", "e5", "Nf3", "Nc6", "Bc4"]) { position.play(move) }
    XCTAssertEqual(book.opening(at: position)?.name, "Italian Game")
  }
}
