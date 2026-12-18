import Foundation

/// An engine evaluation from the point of view of the side to move.
public enum EngineScore: Hashable, Sendable, Codable {
  /// Centipawns: +100 means the side to move is about a pawn ahead.
  case centipawns(Int)
  /// Moves to mate: positive means the side to move mates, negative means it gets mated.
  /// `mate(0)` only occurs in positions that are already checkmate.
  case mate(Int)

  public func negated() -> EngineScore {
    switch self {
    case .centipawns(let cp): .centipawns(-cp)
    case .mate(let n): .mate(-n)
    }
  }

  /// The same score from White's point of view.
  public func whitePerspective(sideToMove: Side) -> EngineScore {
    sideToMove == .white ? self : negated()
  }

  /// Chance of winning (0...1) for the side this score belongs to.
  public var winProbability: Double {
    switch self {
    case .centipawns(let cp): WinProbability.fromCentipawns(cp)
    case .mate(let n): n > 0 ? 1 : 0
    }
  }

  /// Expected score (0...1) for the side this score belongs to, with mates counted as
  /// ±10 pawns like lichess does. Used for move classification and accuracy.
  public var expectedScore: Double {
    WinProbability.fromCentipawns(cappedCentipawns)
  }

  /// Centipawns limited to ±1000; mates count as ±1000.
  public var cappedCentipawns: Int {
    switch self {
    case .centipawns(let cp): max(-1000, min(1000, cp))
    case .mate(let n): n > 0 ? 1000 : -1000
    }
  }

  /// Display text such as `+0.34`, `-1.20`, `M3` or `-M2`. Call on a White-perspective score.
  public var displayText: String {
    switch self {
    case .centipawns(let cp):
      let pawns = Double(cp) / 100
      return cp == 0 ? "0.00" : String(format: "%+.2f", pawns)
    case .mate(let n):
      return n >= 0 ? "M\(n)" : "-M\(-n)"
    }
  }
}

public enum WinProbability {
  /// lichess formula: https://lichess.org/page/accuracy
  public static func fromCentipawns(_ cp: Int) -> Double {
    let clamped = Double(max(-1000, min(1000, cp)))
    let percent = 50 + 50 * (2 / (1 + exp(-0.00368208 * clamped)) - 1)
    return percent / 100
  }
}
