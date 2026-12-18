/// The two players.
public enum Side: String, Sendable, Hashable, Codable, CaseIterable {
  case white, black

  public var opposite: Side { self == .white ? .black : .white }
}

/// Kinds of chess pieces.
public enum PieceKind: String, Sendable, Hashable, Codable, CaseIterable {
  case pawn, knight, bishop, rook, queen, king

  /// Standard (English) SAN letter, empty for pawns.
  public var sanLetter: String {
    switch self {
    case .pawn: ""
    case .knight: "N"
    case .bishop: "B"
    case .rook: "R"
    case .queen: "Q"
    case .king: "K"
    }
  }

  /// Usual material value in pawns.
  public var value: Int {
    switch self {
    case .pawn: 1
    case .knight, .bishop: 3
    case .rook: 5
    case .queen: 9
    case .king: 0
    }
  }

  /// Pieces a pawn may promote to, most common first.
  public static let promotionChoices: [PieceKind] = [.queen, .knight, .rook, .bishop]
}

/// A piece of a given kind and side.
public struct ColoredPiece: Hashable, Sendable, Codable {
  public let kind: PieceKind
  public let side: Side

  public init(_ kind: PieceKind, _ side: Side) {
    self.kind = kind
    self.side = side
  }

  /// Asset name of the piece image, e.g. `wK`, `bP`.
  public var assetName: String {
    (side == .white ? "w" : "b") + (kind == .pawn ? "P" : kind.sanLetter)
  }
}

/// A board square. Index 0 is a1, 7 is h1, 63 is h8.
public struct Square: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
  public let index: Int

  init(index: Int) {
    precondition((0..<64).contains(index), "Square index out of range")
    self.index = index
  }

  /// `file` and `rank` are 0-based (file 0 = a, rank 0 = first rank).
  public init?(file: Int, rank: Int) {
    guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
    self.index = rank * 8 + file
  }

  /// Parses algebraic names like `e4`.
  public init?(_ name: String) {
    let chars = Array(name.lowercased())
    guard chars.count == 2,
      let f = chars[0].asciiValue, let r = chars[1].asciiValue,
      (97...104).contains(f), (49...56).contains(r)
    else { return nil }
    self.index = Int(r - 49) * 8 + Int(f - 97)
  }

  public var file: Int { index % 8 }
  public var rank: Int { index / 8 }
  public var fileLetter: String { String(UnicodeScalar(UInt8(97 + file))) }
  public var name: String { fileLetter + String(rank + 1) }
  public var description: String { name }
  public var isLight: Bool { (file + rank) % 2 == 1 }

  public func offset(file df: Int, rank dr: Int) -> Square? {
    Square(file: file + df, rank: rank + dr)
  }

  public static let all: [Square] = (0..<64).map { Square(index: $0) }

  public static func < (lhs: Square, rhs: Square) -> Bool { lhs.index < rhs.index }
}

/// A move given by its squares (and promotion piece), independent of a position.
public struct ChessMove: Hashable, Sendable, Codable, CustomStringConvertible {
  public let from: Square
  public let to: Square
  public let promotion: PieceKind?

  public init(from: Square, to: Square, promotion: PieceKind? = nil) {
    self.from = from
    self.to = to
    self.promotion = promotion
  }

  /// Parses UCI notation such as `e2e4` or `e7e8q`.
  public init?(uci: String) {
    let chars = Array(uci)
    guard chars.count == 4 || chars.count == 5,
      let from = Square(String(chars[0...1])),
      let to = Square(String(chars[2...3]))
    else { return nil }
    var promotion: PieceKind?
    if chars.count == 5 {
      switch chars[4] {
      case "q": promotion = .queen
      case "r": promotion = .rook
      case "b": promotion = .bishop
      case "n": promotion = .knight
      default: return nil
      }
    }
    self.init(from: from, to: to, promotion: promotion)
  }

  public var uci: String {
    from.name + to.name + (promotion.map { $0.sanLetter.lowercased() } ?? "")
  }

  public var description: String { uci }
}

/// A move that was played in a concrete position, with everything the UI needs.
public struct PlayedMove: Hashable, Sendable {
  public let move: ChessMove
  /// SAN in English notation, e.g. `Nxe5+`. Use `SANFormatter` for display.
  public let san: String
  public let piece: ColoredPiece
  public let captured: ColoredPiece?
  public let isCastle: Bool
  public let givesCheck: Bool
  public let isCheckmate: Bool
}

/// Result state of a position or game.
public enum GameStatus: Hashable, Sendable {
  case ongoing
  case checkmate(winner: Side)
  case stalemate
  case insufficientMaterial
  case fiftyMoveRule
  case threefoldRepetition

  public var isOver: Bool { self != .ongoing }
}
