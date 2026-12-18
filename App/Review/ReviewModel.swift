import ChessCore
import Foundation
import Observation
import SwiftUI

/// State of the game review screen: the game line, the cursor and the computed report.
@Observable
final class ReviewModel {
  let game: StoredGame
  private(set) var line: GameLine
  private(set) var report: GameReport?
  private(set) var evaluations: [PositionEvaluation]?
  var orientation: Side
  /// Remaining clock seconds after each move (nil where unknown).
  let clocks: [Double?]

  init(game: StoredGame, userSide: Side?) {
    self.game = game
    line = game.makeLine()
    orientation = userSide ?? .white
    clocks = (game.clocks ?? "").split(separator: ",", omittingEmptySubsequences: false).map { Double($0) }
  }

  /// Builds the report from the stored evaluations (in the background).
  func loadReport() async {
    guard let evaluations = game.evaluations else {
      report = nil
      self.evaluations = nil
      return
    }
    let start = game.startPosition
    let moves = game.moves
    let bookPlies = game.bookPlies
    let built = await Task.detached(priority: .userInitiated) {
      GameReport.build(start: start, moves: moves, evaluations: evaluations, bookPlies: bookPlies)
    }.value
    self.evaluations = evaluations
    report = built
  }

  // MARK: - Current position

  var index: Int { line.currentIndex }

  /// Review of the move that led to the shown position.
  var currentReview: MoveReview? {
    guard let report, index > 0, index <= report.moves.count else { return nil }
    return report.moves[index - 1]
  }

  var whiteScore: EngineScore? {
    guard let report, report.whiteScores.indices.contains(index) else { return nil }
    return report.whiteScores[index]
  }

  /// The better move, drawn when the played move was not the best one.
  var arrows: [BoardArrow] {
    guard let review = currentReview, let best = review.bestMove, !review.isBestMove,
      review.classification != .book, review.classification != .forced
    else { return [] }
    return [BoardArrow(from: best.from, to: best.to, color: Color(hex: 0x15781B))]
  }

  var badge: SquareBadge? {
    currentReview.map { SquareBadge(square: $0.played.move.to, classification: $0.classification) }
  }

  /// Clock of `side` at the shown position: the time left after its last move.
  func clock(of side: Side) -> Double? {
    let start = line.startPosition.sideToMove
    var ply = index - 1
    while ply >= 0 {
      let mover = ply % 2 == 0 ? start : start.opposite
      if mover == side { return ply < clocks.count ? clocks[ply] : nil }
      ply -= 1
    }
    return nil
  }

  func puzzles(for side: Side?) -> [MistakePuzzle] {
    guard let report, let evaluations else { return [] }
    return report.puzzles(gameID: game.gameID, side: side, evaluations: evaluations, start: game.startPosition)
  }

  /// "12." or "12…" for the move at `ply`.
  func moveNumber(ply: Int) -> String {
    let start = line.startPosition
    let offset = start.sideToMove == .white ? 0 : 1
    let number = start.fullmoveNumber + (ply + offset) / 2
    return (ply + offset) % 2 == 0 ? "\(number)." : "\(number)…"
  }

  /// Full move number in which the game left the opening book.
  var leftBookMoveNumber: Int {
    let start = line.startPosition
    let offset = start.sideToMove == .white ? 0 : 1
    return start.fullmoveNumber + (game.bookPlies + offset) / 2
  }

  // MARK: - Navigation

  func goBack() {
    guard line.canGoBack else { return }
    line.goBack()
  }

  func goForward() {
    guard line.canGoForward else { return }
    line.goForward()
    if let move = line.lastMove { SoundPlayer.shared.play(for: move, status: line.status) }
  }

  func goToStart() { line.goToStart() }
  func goToEnd() { line.goToEnd() }
  func go(to index: Int) { line.go(to: index) }
  func flip() { orientation = orientation.opposite }
}
