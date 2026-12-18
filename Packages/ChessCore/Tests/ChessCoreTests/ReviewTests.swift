import XCTest

@testable import ChessCore

final class ReviewTests: XCTestCase {
  private func moves(_ sans: [String], from start: ChessPosition = ChessPosition()) -> [ChessMove] {
    var position = start
    return sans.map { san in
      let move = position.move(fromSAN: san)!
      position.play(move)
      return move
    }
  }

  private func eval(_ cp: Int, _ pv: String, second: Int? = nil) -> PositionEvaluation {
    PositionEvaluation(score: .centipawns(cp), pv: [pv], secondScore: second.map(EngineScore.centipawns), depth: 18)
  }

  /// 1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 where White always plays the engine's move and
  /// Black's moves lose more and more (scores are from the side to move's point of view).
  private let thresholdGame = ["e4", "e5", "Nf3", "Nc6", "Bc4", "Bc5", "c3", "Nf6"]
  private var thresholdEvaluations: [PositionEvaluation] {
    [
      eval(20, "e2e4"), eval(0, "a7a6"),
      eval(20, "g1f3"), eval(0, "a7a6"),
      eval(50, "f1c4"), eval(0, "a7a6"),
      eval(100, "c2c3"), eval(0, "a7a6"),
      eval(300, "d2d4"),
    ]
  }

  func testClassificationThresholds() throws {
    let report = try XCTUnwrap(
      GameReport.build(
        start: ChessPosition(), moves: moves(thresholdGame), evaluations: thresholdEvaluations, bookPlies: 0))
    XCTAssertEqual(
      report.moves.map(\.classification),
      [.best, .excellent, .best, .good, .best, .inaccuracy, .best, .blunder])
    XCTAssertEqual(report.count(.blunder, for: .black), 1)
    let white = try XCTUnwrap(report.accuracyWhite)
    let black = try XCTUnwrap(report.accuracyBlack)
    XCTAssertGreaterThan(white, black)
    XCTAssertEqual(report.whiteScores.count, 9)
    XCTAssertEqual(report.moves[7].bestLine, ["a6"])
  }

  func testBookMovesComeFirst() throws {
    let report = try XCTUnwrap(
      GameReport.build(
        start: ChessPosition(), moves: moves(thresholdGame), evaluations: thresholdEvaluations, bookPlies: 2))
    XCTAssertEqual(report.moves[0].classification, .book)
    XCTAssertEqual(report.moves[1].classification, .book)
    XCTAssertEqual(report.moves[2].classification, .best)
  }

  func testAllowsMateInsight() throws {
    var evaluations = thresholdEvaluations
    evaluations[8] = PositionEvaluation(score: .mate(3), pv: ["d1b3"], depth: 18)
    let report = try XCTUnwrap(
      GameReport.build(start: ChessPosition(), moves: moves(thresholdGame), evaluations: evaluations, bookPlies: 0))
    XCTAssertEqual(report.moves[7].classification, .blunder)
    XCTAssertEqual(report.moves[7].insight, .allowsMate(3))
  }

  func testForcedMove() throws {
    let start = try XCTUnwrap(ChessPosition(fen: "k7/8/8/8/8/8/1R6/K6R b - - 0 1"))
    let report = try XCTUnwrap(
      GameReport.build(
        start: start, moves: moves(["Ka7"], from: start),
        evaluations: [eval(-500, "a8a7"), eval(500, "h1h8")], bookPlies: 0))
    XCTAssertEqual(report.moves[0].classification, .forced)
  }

  func testGreatMoveWhenEverythingElseLoses() throws {
    let report = try XCTUnwrap(
      GameReport.build(
        start: ChessPosition(), moves: moves(["e4"]),
        evaluations: [eval(20, "e2e4", second: -400), eval(-20, "e7e5")], bookPlies: 0))
    XCTAssertEqual(report.moves[0].classification, .great)
  }

  func testBrilliantSacrifice() throws {
    // The queen goes from a5 to c5 where the d6 pawn can take it, and the engine says it is best.
    let start = try XCTUnwrap(ChessPosition(fen: "4k3/8/3p4/Q7/8/8/8/4K3 w - - 0 1"))
    let report = try XCTUnwrap(
      GameReport.build(
        start: start, moves: moves(["Qc5"], from: start),
        evaluations: [eval(0, "a5c5"), eval(0, "d6c5")], bookPlies: 0))
    XCTAssertEqual(report.moves[0].classification, .brilliant)
    XCTAssertEqual(report.moves[0].insight, .sacrifice(.queen))
  }

  func testHangingQueenIsExplained() throws {
    let start = try XCTUnwrap(ChessPosition(fen: "4k3/8/3p4/Q7/8/8/8/4K3 w - - 0 1"))
    let report = try XCTUnwrap(
      GameReport.build(
        start: start, moves: moves(["Qc5"], from: start),
        evaluations: [eval(900, "e1d2"), eval(0, "d6c5")], bookPlies: 0))
    XCTAssertEqual(report.moves[0].classification, .blunder)
    XCTAssertEqual(report.moves[0].insight, .losesPiece(.queen))
  }

  /// Black blunders with 1...e5, then White fails to punish it with 2. Nf3.
  private var missGame: (moves: [ChessMove], evaluations: [PositionEvaluation]) {
    (
      moves(["e4", "e5", "Nf3"]),
      [eval(20, "e2e4"), eval(0, "c7c5"), eval(300, "d2d4"), eval(0, "b8c6")]
    )
  }

  func testMissAfterOpponentMistake() throws {
    let game = missGame
    let report = try XCTUnwrap(
      GameReport.build(start: ChessPosition(), moves: game.moves, evaluations: game.evaluations, bookPlies: 0))
    XCTAssertEqual(report.moves[1].classification, .blunder)
    XCTAssertEqual(report.moves[2].classification, .miss)
  }

  func testPuzzlesFromMistakes() throws {
    let game = missGame
    let report = try XCTUnwrap(
      GameReport.build(start: ChessPosition(), moves: game.moves, evaluations: game.evaluations, bookPlies: 0))
    let puzzles = report.puzzles(gameID: "g1", side: .white, evaluations: game.evaluations, start: ChessPosition())
    XCTAssertEqual(puzzles.count, 1)
    let puzzle = try XCTUnwrap(puzzles.first)
    XCTAssertEqual(puzzle.ply, 2)
    XCTAssertEqual(puzzle.bestMove, "d2d4")
    XCTAssertEqual(puzzle.side, .white)
    XCTAssertEqual(puzzle.id, "g1-2")

    XCTAssertEqual(puzzle.verdict(for: ChessMove(uci: "d2d4")!, scoreAfter: nil), .solved)
    XCTAssertNil(puzzle.verdict(for: ChessMove(uci: "b1c3")!, scoreAfter: nil))
    XCTAssertEqual(puzzle.verdict(for: ChessMove(uci: "b1c3")!, scoreAfter: .centipawns(-280)), .solvedAlternative)
    guard case .wrong = puzzle.verdict(for: ChessMove(uci: "b1c3")!, scoreAfter: .centipawns(0)) else {
      return XCTFail("a move that throws the advantage away must be wrong")
    }
    XCTAssertEqual(report.puzzles(gameID: "g1", side: nil, evaluations: game.evaluations, start: ChessPosition()).count, 2)
  }

  func testRejectsMismatchedEvaluations() {
    XCTAssertNil(
      GameReport.build(start: ChessPosition(), moves: moves(["e4"]), evaluations: [eval(20, "e2e4")], bookPlies: 0))
  }

  func testTerminalEvaluation() throws {
    let mate = try XCTUnwrap(ChessPosition(fen: "rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3"))
    XCTAssertEqual(PositionEvaluation.terminal(mate)?.score, .mate(0))
    XCTAssertNil(PositionEvaluation.terminal(ChessPosition()))
  }

  // MARK: Accuracy

  func testMoveAccuracy() {
    XCTAssertEqual(Accuracy.move(winBefore: 50, winAfter: 50), 100)
    XCTAssertEqual(Accuracy.move(winBefore: 50, winAfter: 70), 100)
    XCTAssertEqual(Accuracy.move(winBefore: 60, winAfter: 40), 41.0, accuracy: 0.1)
    XCTAssertEqual(Accuracy.move(winBefore: 100, winAfter: 0), 0)
  }

  func testPerfectGameAccuracy() {
    let accuracy = Accuracy.game(whiteWinPercents: [50, 50, 50, 50, 50], firstMover: .white)
    XCTAssertEqual(accuracy.white ?? 0, 100, accuracy: 0.0001)
    XCTAssertEqual(accuracy.black ?? 0, 100, accuracy: 0.0001)
  }

  func testRatingEstimate() {
    XCTAssertEqual(RatingEstimate.rating(acpl: 0), 3100)
    XCTAssertEqual(RatingEstimate.rating(acpl: 50), 1880)
  }

  func testExpectedScoreTreatsMateAsTenPawns() {
    XCTAssertEqual(EngineScore.mate(3).expectedScore, EngineScore.centipawns(1000).expectedScore)
    XCTAssertEqual(EngineScore.mate(0).expectedScore, EngineScore.centipawns(-1000).expectedScore)
  }
}
