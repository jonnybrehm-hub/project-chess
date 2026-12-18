import ChessKit
import Foundation

/// A legal chess position. Wraps chesskit-swift's `Board` so the rest of the app
/// never depends on that library directly.
public struct ChessPosition: Sendable, Equatable, CustomStringConvertible {
  private var board: Board

  public static let startFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

  /// The standard starting position.
  public init() {
    board = Board(position: .standard)
  }

  /// Fails for malformed FEN or positions without exactly one king per side.
  public init?(fen: String) {
    let trimmed = fen.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let position = ChessKit.Position(fen: trimmed) else { return nil }
    let kings = position.pieces.filter { $0.kind == .king }
    guard kings.filter({ $0.color == .white }).count == 1,
      kings.filter({ $0.color == .black }).count == 1
    else { return nil }
    board = Board(position: position)
  }

  public static func == (lhs: ChessPosition, rhs: ChessPosition) -> Bool { lhs.fen == rhs.fen }

  public var description: String { fen }

  // MARK: - State

  public var fen: String { board.position.fen }

  /// FEN without the move counters: identifies a position for repetition and opening lookups.
  /// The en passant square only counts if a pawn could actually capture there (chesskit-swift
  /// writes it after every double push, which would hide transpositions).
  public var positionKey: String {
    let fields = fen.split(separator: " ")
    guard fields.count >= 4 else { return fen }
    var enPassant = String(fields[3])
    if let target = Square(enPassant) {
      let side = sideToMove
      let pawnRank = side == .white ? 4 : 3
      let canCapture = [-1, 1].contains { df in
        guard let square = Square(file: target.file + df, rank: pawnRank) else { return false }
        return piece(at: square) == ColoredPiece(.pawn, side)
      }
      if !canCapture { enPassant = "-" }
    }
    return "\(fields[0]) \(fields[1]) \(fields[2]) \(enPassant)"
  }

  public var sideToMove: Side { Side(board.position.sideToMove) }
  public var halfmoveClock: Int { board.position.clock.halfmoves }
  public var fullmoveNumber: Int { board.position.clock.fullmoves }

  public var pieces: [Square: ColoredPiece] {
    var result: [Square: ColoredPiece] = [:]
    for piece in board.position.pieces {
      result[Square(piece.square)] = ColoredPiece(piece)
    }
    return result
  }

  public func piece(at square: Square) -> ColoredPiece? {
    board.position.piece(at: square.ck).map(ColoredPiece.init)
  }

  public func kingSquare(of side: Side) -> Square? {
    board.position.pieces
      .first { $0.kind == .king && Side($0.color) == side }
      .map { Square($0.square) }
  }

  public var isInCheck: Bool {
    guard let king = kingSquare(of: sideToMove) else { return false }
    return AttackMap.isAttacked(king, by: sideToMove.opposite, pieces: pieces)
  }

  /// Status of this position alone (repetition is tracked by `GameLine`).
  public var status: GameStatus {
    if legalMoves.isEmpty {
      return isInCheck ? .checkmate(winner: sideToMove.opposite) : .stalemate
    }
    if board.position.hasInsufficientMaterial { return .insufficientMaterial }
    if halfmoveClock >= 100 { return .fiftyMoveRule }
    return .ongoing
  }

  // MARK: - Moves

  /// Destination squares of the piece on `from`, if it belongs to the side to move.
  public func legalDestinations(from: Square) -> [Square] {
    guard let piece = board.position.piece(at: from.ck),
      piece.color == board.position.sideToMove
    else { return [] }
    return board.legalMoves(forPieceAt: from.ck).map(Square.init)
  }

  /// True if moving from `from` to `to` is a legal pawn move onto the last rank.
  public func isPromotion(from: Square, to: Square) -> Bool {
    guard let piece = piece(at: from), piece.kind == .pawn,
      piece.side == sideToMove,
      to.rank == (piece.side == .white ? 7 : 0)
    else { return false }
    return legalDestinations(from: from).contains(to)
  }

  /// All legal moves for the side to move (promotions expanded to all four pieces).
  public var legalMoves: [ChessMove] {
    var moves: [ChessMove] = []
    let side = board.position.sideToMove
    for piece in board.position.pieces where piece.color == side {
      let from = Square(piece.square)
      for target in board.legalMoves(forPieceAt: piece.square) {
        let to = Square(target)
        if piece.kind == .pawn && (to.rank == 7 || to.rank == 0) {
          for kind in PieceKind.promotionChoices {
            moves.append(ChessMove(from: from, to: to, promotion: kind))
          }
        } else {
          moves.append(ChessMove(from: from, to: to))
        }
      }
    }
    return moves
  }

  public func isLegal(_ move: ChessMove) -> Bool {
    var copy = self
    return copy.play(move) != nil
  }

  /// Plays `move` if legal. Promotions must name the piece. Returns nil for illegal moves.
  @discardableResult
  public mutating func play(_ move: ChessMove) -> PlayedMove? {
    guard let piece = board.position.piece(at: move.from.ck),
      piece.color == board.position.sideToMove,
      board.canMove(pieceAt: move.from.ck, to: move.to.ck)
    else { return nil }

    let needsPromotion = piece.kind == .pawn && (move.to.rank == 7 || move.to.rank == 0)
    guard needsPromotion == (move.promotion != nil) else { return nil }
    if let promotion = move.promotion, promotion == .pawn || promotion == .king { return nil }

    var next = board
    guard var played = next.move(pieceAt: move.from.ck, to: move.to.ck) else { return nil }
    if let promotion = move.promotion {
      played = next.completePromotion(of: played, to: promotion.ck)
    }
    board = next

    var captured: ColoredPiece?
    var isCastle = false
    switch played.result {
    case .capture(let p): captured = ColoredPiece(p)
    case .castle: isCastle = true
    case .move: break
    }

    return PlayedMove(
      move: move,
      san: played.san,
      piece: ColoredPiece(piece),
      captured: captured,
      isCastle: isCastle,
      givesCheck: played.checkState == .check || played.checkState == .checkmate,
      isCheckmate: played.checkState == .checkmate
    )
  }

  /// Returns the position after `move`, or nil if it is illegal.
  public func playing(_ move: ChessMove) -> ChessPosition? {
    var copy = self
    return copy.play(move) == nil ? nil : copy
  }

  /// Finds the legal move matching a SAN string (English notation, check signs optional).
  /// Also accepts castling with zeros, `e8Q` without `=` and long forms like `Ng1-f3`.
  public func move(fromSAN san: String) -> ChessMove? {
    let text = SANFormatter.normalized(san)
    let side = sideToMove

    if text == "O-O" || text == "O-O-O" {
      guard let king = kingSquare(of: side),
        let target = king.offset(file: text == "O-O" ? 2 : -2, rank: 0),
        legalDestinations(from: king).contains(target)
      else { return nil }
      return ChessMove(from: king, to: target)
    }

    var body = Array(text)
    var promotion: PieceKind?
    if body.count >= 3, let last = body.last, last.isASCII,
      let kind = Self.pieceKind(letter: Character(last.uppercased())),
      kind != .king, body[body.count - 2] == "=" || body[body.count - 2].isNumber
    {
      promotion = kind
      body.removeLast()
      if body.last == "=" { body.removeLast() }
    }
    guard body.count >= 2, let to = Square(String(body[(body.count - 2)...])) else { return nil }

    var prefix = body[..<(body.count - 2)].filter { $0 != "x" && $0 != "-" && $0 != ":" }
    var kind = PieceKind.pawn
    if let first = prefix.first, let pieceKind = Self.pieceKind(letter: first) {
      kind = pieceKind
      prefix.removeFirst()
    }
    let fileHint = prefix.first { ("a"..."h").contains($0) }.map { Int($0.asciiValue! - 97) }
    let rankHint = prefix.first { ("1"..."8").contains($0) }.map { Int($0.asciiValue! - 49) }

    let candidates = board.position.pieces
      .filter { PieceKind($0.kind) == kind && Side($0.color) == side }
      .map { Square($0.square) }
      .filter { from in
        (fileHint == nil || from.file == fileHint) && (rankHint == nil || from.rank == rankHint)
          && legalDestinations(from: from).contains(to)
      }

    let needsPromotion = kind == .pawn && (to.rank == 7 || to.rank == 0)
    guard needsPromotion == (promotion != nil) else { return nil }
    if candidates.count == 1 {
      return ChessMove(from: candidates[0], to: to, promotion: promotion)
    }
    // Ambiguous (non-standard) SAN: compare against the SAN each candidate produces.
    for from in candidates {
      let move = ChessMove(from: from, to: to, promotion: promotion)
      var copy = self
      if let played = copy.play(move), SANFormatter.normalized(played.san) == text {
        return move
      }
    }
    return nil
  }

  private static func pieceKind(letter: Character) -> PieceKind? {
    switch letter {
    case "N": .knight
    case "B": .bishop
    case "R": .rook
    case "Q": .queen
    case "K": .king
    default: nil
    }
  }

  /// Number of legal moves (1 means the move is forced).
  public var legalMoveCount: Int { legalMoves.count }

  /// Converts a line of UCI moves (e.g. an engine PV) into SAN. Stops at the first illegal move.
  public func sanLine(uciMoves: [String], limit: Int? = nil) -> [String] {
    var position = self
    var result: [String] = []
    for uci in uciMoves.prefix(limit ?? uciMoves.count) {
      guard let move = ChessMove(uci: uci), let played = position.play(move) else { break }
      result.append(played.san)
    }
    return result
  }

  /// Counts leaf nodes of the legal move tree (used to verify move generation).
  public func perft(_ depth: Int) -> Int {
    if depth == 0 { return 1 }
    let moves = legalMoves
    if depth == 1 { return moves.count }
    var nodes = 0
    for move in moves {
      if let next = playing(move) {
        nodes += next.perft(depth - 1)
      }
    }
    return nodes
  }
}

// MARK: - Bridging to ChessKit

extension Side {
  init(_ color: ChessKit.Piece.Color) { self = color == .white ? .white : .black }
}

extension PieceKind {
  init(_ kind: ChessKit.Piece.Kind) {
    switch kind {
    case .pawn: self = .pawn
    case .knight: self = .knight
    case .bishop: self = .bishop
    case .rook: self = .rook
    case .queen: self = .queen
    case .king: self = .king
    }
  }

  var ck: ChessKit.Piece.Kind {
    switch self {
    case .pawn: .pawn
    case .knight: .knight
    case .bishop: .bishop
    case .rook: .rook
    case .queen: .queen
    case .king: .king
    }
  }
}

extension ColoredPiece {
  init(_ piece: ChessKit.Piece) {
    self.init(PieceKind(piece.kind), Side(piece.color))
  }
}

extension Square {
  init(_ square: ChessKit.Square) { self.init(index: square.rawValue) }
  var ck: ChessKit.Square { ChessKit.Square(rawValue: index)! }
}
