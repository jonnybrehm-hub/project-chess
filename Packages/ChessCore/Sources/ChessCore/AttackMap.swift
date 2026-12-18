/// Square-attack detection, independent of chesskit-swift (whose `Board.state`
/// is unreliable for positions loaded from FEN).
enum AttackMap {
  private static let knightJumps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
  private static let kingSteps = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
  private static let rookRays = [(1, 0), (-1, 0), (0, 1), (0, -1)]
  private static let bishopRays = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

  static func isAttacked(_ square: Square, by attacker: Side, pieces: [Square: ColoredPiece]) -> Bool {
    // A pawn attacks diagonally forward, so it stands one rank "behind" the target.
    let pawnRank = attacker == .white ? -1 : 1
    for df in [-1, 1] {
      if let s = square.offset(file: df, rank: pawnRank), pieces[s] == ColoredPiece(.pawn, attacker) {
        return true
      }
    }
    for (df, dr) in knightJumps {
      if let s = square.offset(file: df, rank: dr), pieces[s] == ColoredPiece(.knight, attacker) {
        return true
      }
    }
    for (df, dr) in kingSteps {
      if let s = square.offset(file: df, rank: dr), pieces[s] == ColoredPiece(.king, attacker) {
        return true
      }
    }
    if slides(from: square, rays: rookRays, finds: [.rook, .queen], of: attacker, in: pieces) { return true }
    if slides(from: square, rays: bishopRays, finds: [.bishop, .queen], of: attacker, in: pieces) { return true }
    return false
  }

  /// Kinds of all `attacker` pieces that attack `square` (pins are ignored).
  static func attackers(of square: Square, by attacker: Side, pieces: [Square: ColoredPiece]) -> [PieceKind] {
    var result: [PieceKind] = []
    let pawnRank = attacker == .white ? -1 : 1
    for df in [-1, 1] {
      if let s = square.offset(file: df, rank: pawnRank), pieces[s] == ColoredPiece(.pawn, attacker) {
        result.append(.pawn)
      }
    }
    for (df, dr) in knightJumps {
      if let s = square.offset(file: df, rank: dr), pieces[s] == ColoredPiece(.knight, attacker) {
        result.append(.knight)
      }
    }
    for (df, dr) in kingSteps {
      if let s = square.offset(file: df, rank: dr), pieces[s] == ColoredPiece(.king, attacker) {
        result.append(.king)
      }
    }
    let sliders: [([(Int, Int)], Set<PieceKind>)] = [(rookRays, [.rook, .queen]), (bishopRays, [.bishop, .queen])]
    for (rays, kinds) in sliders {
      for (df, dr) in rays {
        var current = square.offset(file: df, rank: dr)
        while let s = current {
          if let piece = pieces[s] {
            if piece.side == attacker && kinds.contains(piece.kind) { result.append(piece.kind) }
            break
          }
          current = s.offset(file: df, rank: dr)
        }
      }
    }
    return result
  }

  /// True if the piece on `square` can be won: it is attacked and either undefended or
  /// attacked by a cheaper piece. A rough static check, good enough to spot sacrifices.
  static func isHanging(_ square: Square, pieces: [Square: ColoredPiece]) -> Bool {
    guard let piece = pieces[square], piece.kind != .king else { return false }
    let threats = attackers(of: square, by: piece.side.opposite, pieces: pieces)
    guard !threats.isEmpty else { return false }
    if !isAttacked(square, by: piece.side, pieces: pieces) { return true }
    // A king cannot capture a defended piece.
    guard let cheapest = threats.filter({ $0 != .king }).map(\.value).min() else { return false }
    return cheapest < piece.kind.value
  }

  private static func slides(
    from square: Square, rays: [(Int, Int)], finds kinds: Set<PieceKind>,
    of side: Side, in pieces: [Square: ColoredPiece]
  ) -> Bool {
    for (df, dr) in rays {
      var current = square.offset(file: df, rank: dr)
      while let s = current {
        if let piece = pieces[s] {
          if piece.side == side && kinds.contains(piece.kind) { return true }
          break
        }
        current = s.offset(file: df, rank: dr)
      }
    }
    return false
  }
}
