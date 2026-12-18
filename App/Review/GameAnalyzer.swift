import ChessCore
import Foundation
import Observation
import StockfishKit
import SwiftData

/// Analyses queued games one after another with Stockfish and saves the reviews.
///
/// There is only one engine, so screens that need it themselves (the analysis board,
/// retry puzzles) put a hold on the queue while they are visible. Work continues
/// from the same position once all holds are released.
@Observable
final class GameAnalyzer {
  static let shared = GameAnalyzer()

  /// Game ids waiting for analysis; the first one is analysed now.
  private(set) var queue: [String] = []
  /// Progress of the game being analysed (0...1).
  private(set) var progress: Double = 0
  private(set) var engineUnavailable = false
  private var holds: Set<String> = []

  @ObservationIgnored var modelContext: ModelContext?
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var partial: (id: String, evaluations: [PositionEvaluation])?

  var currentID: String? { queue.first }
  var isPaused: Bool { !holds.isEmpty }

  func isQueued(_ id: String) -> Bool { queue.contains(id) }

  /// Adds games to the queue. `first` moves them to the front (e.g. the game being viewed).
  func enqueue(_ ids: [String], first: Bool = false) {
    let fresh = ids.filter { !queue.contains($0) }
    if first {
      let current = queue.first
      var rest = queue.filter { !ids.contains($0) }
      // Never interrupt the game that is running unless it is one of the new ones.
      if let current, !ids.contains(current), worker != nil {
        rest.removeAll { $0 == current }
        queue = [current] + ids + rest
      } else {
        queue = ids + rest
      }
    } else {
      queue += fresh
    }
    startIfNeeded()
  }

  func remove(_ id: String) {
    guard id != queue.first || worker == nil else { return }
    queue.removeAll { $0 == id }
  }

  /// Stops using the engine until `release(reason)` is called.
  func hold(_ reason: String) {
    holds.insert(reason)
  }

  func release(_ reason: String) {
    holds.remove(reason)
    startIfNeeded()
  }

  // MARK: - Work

  private enum Outcome { case done, failed, paused, engineMissing }

  private func startIfNeeded() {
    guard worker == nil, !queue.isEmpty, holds.isEmpty, modelContext != nil else { return }
    worker = Task {
      var outcome = Outcome.done
      while let id = queue.first, holds.isEmpty {
        outcome = await analyze(id)
        switch outcome {
        case .done, .failed:
          queue.removeAll { $0 == id }
        case .engineMissing:
          queue.removeAll()
        case .paused:
          break
        }
        progress = 0
        if outcome == .paused { break }
      }
      worker = nil
      // Interrupted without a hold: wait a moment instead of spinning.
      if outcome == .paused, holds.isEmpty { try? await Task.sleep(for: .seconds(1)) }
      // Holds may have been released or games queued while the last search finished.
      if holds.isEmpty, !queue.isEmpty { startIfNeeded() }
    }
  }

  private func analyze(_ id: String) async -> Outcome {
    guard let context = modelContext,
      let game = try? context.fetch(FetchDescriptor<StoredGame>()).first(where: { $0.gameID == id })
    else { return .failed }

    var positions = [game.startPosition]
    for move in game.moves {
      guard let next = positions[positions.count - 1].playing(move) else { break }
      positions.append(next)
    }
    guard positions.count > 1 else { return .failed }

    do {
      try await EngineLoader.start(configuration: AppSettings.engineConfiguration)
      engineUnavailable = false
    } catch {
      engineUnavailable = true
      return .engineMissing
    }

    let depth = AppSettings.reviewDepth
    let limit = SearchLimit.depthOrTime(depth: depth, milliseconds: 4000)
    var evaluations = partial?.id == id ? partial?.evaluations ?? [] : []
    var interruptions = 0

    while evaluations.count < positions.count {
      if !holds.isEmpty {
        partial = (id: id, evaluations: evaluations)
        return .paused
      }
      let position = positions[evaluations.count]
      if let terminal = PositionEvaluation.terminal(position) {
        evaluations.append(terminal)
      } else if let snapshot = await StockfishEngine.shared.evaluate(fen: position.fen, limit: limit, multiPV: 2) {
        evaluations.append(PositionEvaluation(snapshot: snapshot))
      } else {
        // Another screen took the engine; try again unless that keeps happening.
        interruptions += 1
        if interruptions > 5 {
          partial = (id: id, evaluations: evaluations)
          return .paused
        }
        try? await Task.sleep(for: .milliseconds(200))
        continue
      }
      progress = Double(evaluations.count) / Double(positions.count)
    }

    partial = nil
    // The game may have been deleted meanwhile.
    guard !game.isDeleted else { return .failed }
    game.storeReview(evaluations: evaluations, depth: depth)
    try? context.save()
    return .done
  }
}

extension PositionEvaluation {
  init(snapshot: AnalysisSnapshot) {
    let best = snapshot.lines.first
    let second = snapshot.lines.count > 1 ? snapshot.lines[1] : nil
    self.init(
      score: best?.score ?? .centipawns(0),
      pv: best?.pv ?? [],
      secondScore: second?.score,
      secondMove: second?.pv.first,
      depth: snapshot.depth)
  }
}
