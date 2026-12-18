import Foundation

/// A named opening, e.g. `C50 Italian Game: Giuoco Piano`.
public struct Opening: Sendable, Hashable, Codable {
  public let eco: String
  public let name: String

  public init(eco: String, name: String) {
    self.eco = eco
    self.name = name
  }

  /// The main name without the variation, e.g. `Italian Game`.
  public var family: String {
    String(name.split(separator: ":").first ?? Substring(name)).trimmingCharacters(in: .whitespaces)
  }
}

/// Where a game stands relative to the opening book.
public struct OpeningMatch: Sendable, Hashable, Codable {
  /// The deepest named opening reached while the game was still in book.
  public let opening: Opening?
  /// Number of plies (half-moves) played in book from the start.
  public let bookPlies: Int
}

/// Opening names and book positions from the lichess chess-openings dataset (CC0).
/// Positions are matched by FEN (without move counters), so transpositions are recognised.
public final class OpeningBook: Sendable {
  private let bookPositions: Set<String>
  private let named: [String: Opening]
  /// Lines whose moves could not be read (should be zero for the bundled data).
  public let unreadableLines: Int

  /// Number of named openings.
  public var count: Int { named.count }

  /// `tsv` has the columns `eco`, `name` and `pgn` (a header row is skipped).
  public init(tsv: String) {
    struct Entry {
      let opening: Opening
      let sans: [String]
    }
    var entries: [Entry] = []
    for line in tsv.split(whereSeparator: \.isNewline) {
      let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
      guard columns.count >= 3, columns[0] != "eco" else { continue }
      let sans = columns[2].split(separator: " ").compactMap { token -> String? in
        token.last == "." ? nil : String(token)
      }
      entries.append(Entry(opening: Opening(eco: String(columns[0]), name: String(columns[1])), sans: sans))
    }
    // Sorting by moves lets consecutive lines share their common prefix below.
    entries.sort { $0.sans.lexicographicallyPrecedes($1.sans) }

    var positions = Set<String>()
    var names: [String: Opening] = [:]
    var failures = 0
    var stack: [(san: String, position: ChessPosition)] = []
    let start = ChessPosition()

    for entry in entries {
      var common = 0
      while common < stack.count, common < entry.sans.count, stack[common].san == entry.sans[common] {
        common += 1
      }
      stack.removeSubrange(common...)
      var complete = true
      for san in entry.sans[common...] {
        var position = stack.last?.position ?? start
        guard let move = position.move(fromSAN: san), position.play(move) != nil else {
          complete = false
          break
        }
        stack.append((san: san, position: position))
        positions.insert(position.positionKey)
      }
      if complete, let lineEnd = stack.last?.position {
        let key = lineEnd.positionKey
        if names[key] == nil { names[key] = entry.opening }
      } else {
        failures += 1
        stack.removeAll()
      }
    }
    bookPositions = positions
    named = names
    unreadableLines = failures
  }

  /// True if the position occurs in any book line.
  public func contains(_ position: ChessPosition) -> Bool {
    bookPositions.contains(position.positionKey)
  }

  /// The opening named after exactly this position, if any.
  public func opening(at position: ChessPosition) -> Opening? {
    named[position.positionKey]
  }

  /// Follows a game from the standard start while it stays in book.
  public func match(start: ChessPosition, moves: [ChessMove]) -> OpeningMatch {
    guard start.positionKey == ChessPosition().positionKey else {
      return OpeningMatch(opening: nil, bookPlies: 0)
    }
    var position = start
    var opening: Opening?
    var plies = 0
    for move in moves {
      guard position.play(move) != nil, contains(position) else { break }
      plies += 1
      opening = self.opening(at: position) ?? opening
    }
    return OpeningMatch(opening: opening, bookPlies: plies)
  }
}
