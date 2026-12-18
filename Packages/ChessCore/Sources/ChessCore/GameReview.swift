import Foundation

/// Stockfish's verdict on one position of a game, stored after the review analysis.
public struct PositionEvaluation: Codable, Sendable, Hashable {
  /// Best line's score from the side to move's point of view.
  public var score: EngineScore
  /// Principal variation in UCI. Empty if the game is over in this position.
  public var pv: [String]
  /// Second-best line (MultiPV 2), used to recognise "only moves".
  public var secondScore: EngineScore?
  public var secondMove: String?
  public var depth: Int

  public init(score: EngineScore, pv: [String], secondScore: EngineScore? = nil, secondMove: String? = nil, depth: Int) {
    self.score = score
    self.pv = pv
    self.secondScore = secondScore
    self.secondMove = secondMove
    self.depth = depth
  }

  public var bestMove: String? { pv.first }

  /// Evaluation of a position without legal moves (checkmate or stalemate), nil otherwise.
  public static func terminal(_ position: ChessPosition) -> PositionEvaluation? {
    switch position.status {
    case .checkmate: PositionEvaluation(score: .mate(0), pv: [], depth: 0)
    case .stalemate: PositionEvaluation(score: .centipawns(0), pv: [], depth: 0)
    default: nil
    }
  }
}

/// Move classes in the style of chess.com's game review.
public enum MoveClass: String, Codable, Sendable, CaseIterable {
  case brilliant, great, best, excellent, good, book, forced, inaccuracy, mistake, miss, blunder

  /// Moves that become "Retry mistakes" puzzles.
  public var isMistake: Bool { self == .mistake || self == .blunder || self == .miss }
}

/// The main reason behind a classification, used for the plain-language explanation.
public enum MoveInsight: Sendable, Hashable {
  case none
  /// After the move the opponent has a forced mate in n.
  case allowsMate(Int)
  /// The best move would have forced mate in n.
  case missedMate(Int)
  /// The opponent's best reply wins this piece.
  case losesPiece(PieceKind)
  /// The best move would have won this piece.
  case missedCapture(PieceKind)
  /// The move offers this piece, and the engine approves (brilliant moves).
  case sacrifice(PieceKind)
}

/// Review of a single move.
public struct MoveReview: Sendable, Hashable, Identifiable {
  public var id: Int { ply }
  /// 0-based index of the move in the game.
  public let ply: Int
  public let side: Side
  public let played: PlayedMove
  public let classification: MoveClass
  public let insight: MoveInsight
  /// Expected-score loss (0...1) compared with the best move.
  public let expectedLoss: Double
  /// lichess-style move accuracy, 0...100.
  public let accuracy: Double
  /// The mover's expected score before the move (with best play) and after it.
  public let winBefore: Double
  public let winAfter: Double
  /// Evaluations from White's point of view.
  public let scoreBefore: EngineScore
  public let scoreAfter: EngineScore
  public let bestMove: ChessMove?
  /// Engine line from the position before the move, in SAN.
  public let bestLine: [String]
  /// The opponent's best continuation after the played move, in SAN.
  public let replyLine: [String]

  public var isBestMove: Bool { bestMove == played.move }
}

/// A position from a game where a mistake was played, to be solved again.
public struct MistakePuzzle: Sendable, Hashable, Identifiable {
  public var id: String { "\(gameID)-\(ply)" }
  public let gameID: String
  public let ply: Int
  public let fen: String
  public let side: Side
  public let playedSAN: String
  public let classification: MoveClass
  /// Moves that count as solutions without asking the engine again (UCI).
  public let goodMoves: [String]
  public let bestMove: String
  /// Expected score with the best move, for judging other answers.
  public let winBefore: Double

  public enum Verdict: Sendable, Hashable {
    case solved
    /// A different move that is about as good as the best one.
    case solvedAlternative
    case wrong(expectedLoss: Double)
  }

  /// Judges an answer. `scoreAfter` is the engine score of the position after `move`
  /// (from the opponent's point of view); it is only needed for moves not in `goodMoves`.
  public func verdict(for move: ChessMove, scoreAfter: EngineScore?) -> Verdict? {
    if goodMoves.contains(move.uci) { return move.uci == bestMove ? .solved : .solvedAlternative }
    guard let scoreAfter else { return nil }
    let loss = winBefore - (1 - scoreAfter.expectedScore)
    return loss <= 0.03 ? .solvedAlternative : .wrong(expectedLoss: max(0, loss))
  }
}

/// The complete review of an analysed game.
public struct GameReport: Sendable {
  public let moves: [MoveReview]
  /// White's evaluation for every position (moves.count + 1 entries).
  public let whiteScores: [EngineScore]
  public let accuracyWhite: Double?
  public let accuracyBlack: Double?
  /// Rough playing strength shown in this game, from the average centipawn loss.
  public let estimatedRatingWhite: Int?
  public let estimatedRatingBlack: Int?
  public let bookPlies: Int

  public func accuracy(of side: Side) -> Double? { side == .white ? accuracyWhite : accuracyBlack }
  public func estimatedRating(of side: Side) -> Int? {
    side == .white ? estimatedRatingWhite : estimatedRatingBlack
  }

  public func count(_ classification: MoveClass, for side: Side) -> Int {
    moves.filter { $0.side == side && $0.classification == classification }.count
  }

  /// White's chance of winning (0...1) per position, for the evaluation graph.
  public var whiteWinChances: [Double] { whiteScores.map(\.expectedScore) }

  /// Mistakes, misses and blunders of `side` (or of both sides) as puzzles.
  public func puzzles(gameID: String, side: Side?, evaluations: [PositionEvaluation], start: ChessPosition)
    -> [MistakePuzzle]
  {
    var position = start
    var result: [MistakePuzzle] = []
    for review in moves {
      defer { position.play(review.played.move) }
      guard review.classification.isMistake, side == nil || review.side == side,
        review.ply < evaluations.count, let best = evaluations[review.ply].bestMove
      else { continue }
      let evaluation = evaluations[review.ply]
      var good = [best]
      if let second = evaluation.secondMove, let secondScore = evaluation.secondScore,
        evaluation.score.expectedScore - secondScore.expectedScore <= 0.02
      {
        good.append(second)
      }
      result.append(
        MistakePuzzle(
          gameID: gameID, ply: review.ply, fen: position.fen, side: review.side,
          playedSAN: review.played.san, classification: review.classification,
          goodMoves: good, bestMove: best, winBefore: evaluation.score.expectedScore))
    }
    return result
  }

  /// Builds the report. `evaluations` needs one entry per position (moves.count + 1).
  public static func build(
    start: ChessPosition, moves: [ChessMove], evaluations: [PositionEvaluation], bookPlies: Int
  ) -> GameReport? {
    guard evaluations.count == moves.count + 1 else { return nil }
    var positions = [start]
    var played: [PlayedMove] = []
    for move in moves {
      var next = positions[positions.count - 1]
      guard let result = next.play(move) else { return nil }
      played.append(result)
      positions.append(next)
    }

    let whiteScores = zip(positions, evaluations).map { position, evaluation in
      evaluation.score.whitePerspective(sideToMove: position.sideToMove)
    }

    var reviews: [MoveReview] = []
    for ply in moves.indices {
      let before = positions[ply]
      let after = positions[ply + 1]
      let evaluation = evaluations[ply]
      let winBefore = evaluation.score.expectedScore
      let winAfter = 1 - evaluations[ply + 1].score.expectedScore
      let loss = max(0, winBefore - winAfter)
      let bestMove = evaluation.bestMove.flatMap(ChessMove.init(uci:))
      let move = played[ply]

      var previous: Previous?
      if ply > 0 {
        let prior = reviews[ply - 1]
        previous = Previous(
          expectedLoss: prior.expectedLoss, moverWinBefore: 1 - prior.winBefore, move: prior.played,
          isBook: prior.classification == .book)
      }

      let (classification, insight) = classify(
        ply: ply, bookPlies: bookPlies, before: before, after: after, played: move,
        evaluation: evaluation, evaluationAfter: evaluations[ply + 1],
        winBefore: winBefore, winAfter: winAfter, loss: loss, previous: previous)

      reviews.append(
        MoveReview(
          ply: ply, side: before.sideToMove, played: move, classification: classification, insight: insight,
          expectedLoss: loss, accuracy: Accuracy.move(winBefore: winBefore * 100, winAfter: winAfter * 100),
          winBefore: winBefore, winAfter: winAfter,
          scoreBefore: whiteScores[ply], scoreAfter: whiteScores[ply + 1],
          bestMove: bestMove,
          bestLine: before.sanLine(uciMoves: evaluation.pv, limit: 8),
          replyLine: after.sanLine(uciMoves: evaluations[ply + 1].pv, limit: 6)))
    }

    let firstMover = start.sideToMove
    let accuracy = Accuracy.game(whiteWinPercents: whiteScores.map { $0.expectedScore * 100 }, firstMover: firstMover)
    return GameReport(
      moves: reviews, whiteScores: whiteScores,
      accuracyWhite: accuracy.white, accuracyBlack: accuracy.black,
      estimatedRatingWhite: RatingEstimate.rating(for: .white, reviews: reviews, bookPlies: bookPlies),
      estimatedRatingBlack: RatingEstimate.rating(for: .black, reviews: reviews, bookPlies: bookPlies),
      bookPlies: bookPlies)
  }

  // MARK: - Classification

  struct Previous {
    let expectedLoss: Double
    /// Expected score of the current mover before the opponent's previous move.
    let moverWinBefore: Double
    let move: PlayedMove
    let isBook: Bool
  }

  static func classify(
    ply: Int, bookPlies: Int, before: ChessPosition, after: ChessPosition, played: PlayedMove,
    evaluation: PositionEvaluation, evaluationAfter: PositionEvaluation,
    winBefore: Double, winAfter: Double, loss: Double, previous: Previous?
  ) -> (MoveClass, MoveInsight) {
    if ply < bookPlies { return (.book, .none) }
    if before.legalMoveCount == 1 { return (.forced, .none) }

    let isBest = evaluation.bestMove == played.move.uci
    var classification = MoveClass.blunder
    if isBest {
      classification = .best
    } else if loss < 0.02 {
      classification = .excellent
    } else if loss < 0.05 {
      classification = .good
    } else if loss < 0.10 {
      classification = .inaccuracy
    } else if loss < 0.20 {
      classification = .mistake
    }

    if classification == .best || classification == .excellent {
      if let sacrificed = sacrificedPiece(before: before, after: after, played: played),
        winAfter >= 0.45, winBefore < 0.95
      {
        return (.brilliant, .sacrifice(sacrificed))
      }
      if isBest, !before.isInCheck, let second = evaluation.secondScore,
        evaluation.score.expectedScore - second.expectedScore >= 0.20,
        !isRecapture(played, previous: previous?.move)
      {
        return (.great, .none)
      }
      return (classification, .none)
    }

    if classification == .mistake || classification == .blunder, let previous, !previous.isBook,
      previous.expectedLoss >= 0.10, winAfter >= previous.moverWinBefore - 0.05
    {
      classification = .miss
    }

    if classification == .good { return (.good, MoveInsight.none) }
    let insight = explain(
      before: before, after: after, played: played, evaluation: evaluation,
      evaluationAfter: evaluationAfter, isBest: isBest)
    return (classification, insight)
  }

  static func explain(
    before: ChessPosition, after: ChessPosition, played: PlayedMove,
    evaluation: PositionEvaluation, evaluationAfter: PositionEvaluation, isBest: Bool
  ) -> MoveInsight {
    let mover = before.sideToMove
    if case .mate(let n) = evaluationAfter.score, n > 0 { return .allowsMate(n) }
    if case .mate(let n) = evaluation.score, n > 0, !isBest {
      // A slower mate is no mistake worth explaining.
      if case .mate(let m) = evaluationAfter.score, m < 0 { return .none }
      return .missedMate(n)
    }
    let capturedValue = played.captured?.kind.value ?? 0
    if let reply = evaluationAfter.bestMove.flatMap(ChessMove.init(uci:)),
      let victim = after.piece(at: reply.to), victim.side == mover,
      victim.kind.value >= 3, victim.kind.value > capturedValue
    {
      return .losesPiece(victim.kind)
    }
    if let best = evaluation.bestMove.flatMap(ChessMove.init(uci:)),
      let target = before.piece(at: best.to), target.side != mover,
      target.kind.value >= 3, capturedValue < target.kind.value
    {
      return .missedCapture(target.kind)
    }
    return .none
  }

  /// A piece (knight or more) that the move leaves en prise and that was safe before,
  /// worth at least two pawns more than what the move captured.
  static func sacrificedPiece(before: ChessPosition, after: ChessPosition, played: PlayedMove) -> PieceKind? {
    let mover = before.sideToMove
    let piecesBefore = before.pieces
    let piecesAfter = after.pieces
    let capturedValue = played.captured?.kind.value ?? 0
    for (square, piece) in piecesAfter where piece.side == mover && piece.kind != .king && piece.kind.value >= 3 {
      guard AttackMap.isHanging(square, pieces: piecesAfter) else { continue }
      let origin = square == played.move.to ? played.move.from : square
      if piecesBefore[origin]?.side == mover, AttackMap.isHanging(origin, pieces: piecesBefore) { continue }
      if piece.kind.value - capturedValue >= 2 { return piece.kind }
    }
    return nil
  }

  static func isRecapture(_ played: PlayedMove, previous: PlayedMove?) -> Bool {
    guard let previous, previous.captured != nil, played.captured != nil else { return false }
    return previous.move.to == played.move.to
  }
}

/// lichess accuracy: https://lichess.org/page/accuracy
public enum Accuracy {
  /// Accuracy of one move from the mover's win percentages (0...100) before and after it.
  public static func move(winBefore: Double, winAfter: Double) -> Double {
    if winAfter >= winBefore { return 100 }
    let difference = winBefore - winAfter
    let raw = 103.1668100711649 * exp(-0.04354415386753951 * difference) - 3.166924740191411
    return min(100, max(0, raw + 1))
  }

  /// Game accuracy per side: the mean of a volatility-weighted mean and the harmonic mean
  /// of the move accuracies. `whiteWinPercents` has one entry per position (0...100).
  public static func game(whiteWinPercents w: [Double], firstMover: Side) -> (white: Double?, black: Double?) {
    let moveCount = w.count - 1
    guard moveCount >= 1 else { return (nil, nil) }
    let windowSize = min(8, max(2, moveCount / 10))
    var windows: [ArraySlice<Double>] = Array(
      repeating: w.prefix(windowSize), count: max(0, min(windowSize, w.count) - 2))
    if w.count >= windowSize {
      for start in 0...(w.count - windowSize) {
        windows.append(w[start..<(start + windowSize)])
      }
    }
    let weights = windows.map { min(12, max(0.5, standardDeviation($0))) }

    var perSide: [Side: [(accuracy: Double, weight: Double)]] = [:]
    for (index, weight) in zip(0..<moveCount, weights) {
      let side = index % 2 == 0 ? firstMover : firstMover.opposite
      let accuracy =
        side == .white
        ? move(winBefore: w[index], winAfter: w[index + 1])
        : move(winBefore: 100 - w[index], winAfter: 100 - w[index + 1])
      perSide[side, default: []].append((accuracy: accuracy, weight: weight))
    }

    func combine(_ values: [(accuracy: Double, weight: Double)]?) -> Double? {
      guard let values, !values.isEmpty else { return nil }
      let weightSum = values.reduce(0.0) { $0 + $1.weight }
      let weighted = values.reduce(0.0) { $0 + $1.accuracy * $1.weight } / weightSum
      let inverseSum = values.reduce(0.0) { $0 + 1 / max($1.accuracy, 0.000_001) }
      let harmonic = Double(values.count) / inverseSum
      return (weighted + harmonic) / 2
    }
    return (combine(perSide[.white]), combine(perSide[.black]))
  }

  static func standardDeviation(_ values: ArraySlice<Double>) -> Double {
    guard !values.isEmpty else { return 0 }
    let mean = values.reduce(0, +) / Double(values.count)
    let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
    return variance.squareRoot()
  }
}

/// Estimates the strength shown in one game from the average centipawn loss (ACPL),
/// using the common approximation rating ≈ 3100 · e^(−0.01 · ACPL). Only a rough guide.
public enum RatingEstimate {
  public static func rating(acpl: Double) -> Int {
    let raw = 3100 * exp(-0.01 * acpl)
    return Int((raw / 10).rounded()) * 10
  }

  static func rating(for side: Side, reviews: [MoveReview], bookPlies: Int) -> Int? {
    let losses = reviews.filter { $0.side == side && $0.ply >= bookPlies }.map { review -> Int in
      let sign = side == .white ? 1 : -1
      let before = sign * review.scoreBefore.cappedCentipawns
      let after = sign * review.scoreAfter.cappedCentipawns
      return max(0, before - after)
    }
    guard losses.count >= 8 else { return nil }
    return rating(acpl: Double(losses.reduce(0, +)) / Double(losses.count))
  }
}
