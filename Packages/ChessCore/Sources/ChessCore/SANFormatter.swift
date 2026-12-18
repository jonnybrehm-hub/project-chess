/// How piece letters are shown to the user.
public enum NotationStyle: String, Sendable, CaseIterable, Codable {
  /// K Q R B N
  case english
  /// K D T L S
  case german
}

public enum SANFormatter {
  /// Converts English SAN (as produced by `ChessPosition`) into the requested style.
  public static func format(_ san: String, style: NotationStyle) -> String {
    guard style == .german else { return san }
    // Files are lowercase, so every uppercase letter except K and O (castling) is a piece letter.
    return String(
      san.map { ch -> Character in
        switch ch {
        case "N": "S"
        case "B": "L"
        case "R": "T"
        case "Q": "D"
        default: ch
        }
      })
  }

  /// SAN without check/mate signs and annotations, for comparisons.
  static func normalized(_ san: String) -> String {
    san.filter { !"+#!?".contains($0) }
      .replacingZeroCastling()
  }
}

extension String {
  /// Some PGN sources write castling with zeros.
  fileprivate func replacingZeroCastling() -> String {
    switch self {
    case "0-0": "O-O"
    case "0-0-0": "O-O-O"
    default: self
    }
  }
}
