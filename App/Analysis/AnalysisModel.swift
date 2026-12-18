import ChessCore
import Foundation
import Observation
import StockfishKit
import SwiftUI

/// Free analysis board: play moves for both sides and see Stockfish's evaluation live.
@Observable
final class AnalysisModel {
  enum EngineState: Equatable {
    case idle, starting, running
    case unavailable
  }

  private(set) var line = GameLine()
  var orientation: Side = .white
  private(set) var engineEnabled = true
  private(set) var snapshot: AnalysisSnapshot?
  private(set) var engineState: EngineState = .idle

  @ObservationIgnored private var analysisTask: Task<Void, Never>?

  var position: ChessPosition { line.currentPosition }

  /// The engine result for the shown position (never a stale one).
  var currentSnapshot: AnalysisSnapshot? {
    guard let snapshot, snapshot.fen == position.fen else { return nil }
    return snapshot
  }

  /// Evaluation of the best line from White's point of view.
  var whiteScore: EngineScore? {
    currentSnapshot?.lines.first.map { $0.score.whitePerspective(sideToMove: position.sideToMove) }
  }

  func arrows(showBestMove: Bool) -> [BoardArrow] {
    guard showBestMove, let uci = currentSnapshot?.lines.first?.pv.first, let move = ChessMove(uci: uci) else {
      return []
    }
    return [BoardArrow(from: move.from, to: move.to, color: Color(hex: 0x15781B))]
  }

  // MARK: - Moves

  func play(_ move: ChessMove) {
    guard let played = line.play(move) else { return }
    SoundPlayer.shared.play(for: played, status: line.status)
    restartAnalysis()
  }

  /// Plays the first move of an engine line.
  func playEngineMove(_ uci: String) {
    if let move = ChessMove(uci: uci) { play(move) }
  }

  func goBack() {
    guard line.canGoBack else { return }
    line.goBack()
    restartAnalysis()
  }

  func goForward() {
    guard line.canGoForward else { return }
    line.goForward()
    if let move = line.lastMove { SoundPlayer.shared.play(for: move, status: line.status) }
    restartAnalysis()
  }

  func goToStart() {
    line.goToStart()
    restartAnalysis()
  }

  func goToEnd() {
    line.goToEnd()
    restartAnalysis()
  }

  func go(to index: Int) {
    line.go(to: index)
    restartAnalysis()
  }

  func flip() {
    orientation = orientation.opposite
  }

  func reset() {
    line = GameLine()
    restartAnalysis()
  }

  /// Loads a game line and shows the position after `index` moves.
  func load(start: ChessPosition, moves: [ChessMove], index: Int, orientation: Side) {
    var newLine = GameLine(start: start)
    for move in moves {
      if newLine.play(move) == nil { break }
    }
    newLine.go(to: index)
    line = newLine
    self.orientation = orientation
    snapshot = nil
  }

  /// Returns false for invalid FEN.
  func load(fen: String) -> Bool {
    guard let position = ChessPosition(fen: fen) else { return false }
    line = GameLine(start: position)
    orientation = position.sideToMove
    restartAnalysis()
    return true
  }

  // MARK: - Engine

  func setEngineEnabled(_ enabled: Bool) {
    engineEnabled = enabled
    restartAnalysis()
  }

  func pauseEngine() {
    analysisTask?.cancel()
    analysisTask = Task { await StockfishEngine.shared.stop() }
  }

  func restartAnalysis() {
    analysisTask?.cancel()
    let position = line.currentPosition
    guard engineEnabled, !position.legalMoves.isEmpty else {
      snapshot = nil
      analysisTask = Task { await StockfishEngine.shared.stop() }
      return
    }

    let fen = position.fen
    let limit = AppSettings.searchLimit
    let lines = AppSettings.engineLines
    let configuration = AppSettings.engineConfiguration

    analysisTask = Task {
      // Debounce fast browsing through a game.
      try? await Task.sleep(for: .milliseconds(120))
      guard !Task.isCancelled else { return }
      do {
        if !(await StockfishEngine.shared.isStarted) { engineState = .starting }
        try await EngineLoader.start(configuration: configuration)
        guard !Task.isCancelled else { return }
        engineState = .running
        let stream = await StockfishEngine.shared.analyze(fen: fen, limit: limit, multiPV: lines)
        for await update in stream {
          guard !Task.isCancelled else { break }
          snapshot = update
        }
      } catch {
        engineState = .unavailable
      }
    }
  }
}

/// Finds the bundled network file and starts Stockfish.
enum EngineLoader {
  static var networkFile: URL? {
    Bundle.main.urls(forResourcesWithExtension: "nnue", subdirectory: nil)?.first
  }

  static func start(configuration: EngineConfiguration) async throws {
    guard let networkFile else { throw EngineError.networkFileMissing("app bundle") }
    try await StockfishEngine.shared.start(networkFile: networkFile, configuration: configuration)
  }
}
