import Foundation

/// A move of the repertoire with an optional explanation.
public struct BookMove: Codable, Hashable, Sendable {
  public var uci: String
  /// English SAN.
  public var san: String
  public var note: LocalizedText

  public init(uci: String, san: String, note: LocalizedText = LocalizedText()) {
    self.uci = uci
    self.san = san
    self.note = note
  }

  public var move: ChessMove? { ChessMove(uci: uci) }
}

/// The owner's opening repertoire for one side, stored by position, so move orders that
/// transpose share their moves. Positions where the owner moves usually have one move
/// (the first one is the main move); opponent positions list the replies prepared for.
public struct RepertoireBook: Codable, Sendable, Equatable {
  public let side: Side
  public private(set) var positions: [String: [BookMove]] = [:]

  public init(side: Side) {
    self.side = side
  }

  public var isEmpty: Bool { positions.isEmpty }

  public func moves(at position: ChessPosition) -> [BookMove] {
    positions[position.positionKey] ?? []
  }

  public func contains(_ move: ChessMove, at position: ChessPosition) -> Bool {
    moves(at: position).contains { $0.uci == move.uci }
  }

  /// Adds a move (merging the note if it exists). Returns false if the move is illegal.
  @discardableResult
  public mutating func add(_ move: ChessMove, at position: ChessPosition, note: LocalizedText = LocalizedText()) -> Bool {
    var next = position
    guard let played = next.play(move) else { return false }
    let key = position.positionKey
    var list = positions[key] ?? []
    if let index = list.firstIndex(where: { $0.uci == move.uci }) {
      list[index].note.merge(note)
    } else {
      list.append(BookMove(uci: move.uci, san: played.san, note: note))
    }
    positions[key] = list
    return true
  }

  /// Removes a move and every position that can no longer be reached.
  public mutating func remove(_ uci: String, at position: ChessPosition) {
    let key = position.positionKey
    positions[key]?.removeAll { $0.uci == uci }
    if positions[key]?.isEmpty == true { positions[key] = nil }
    prune()
  }

  /// Makes `uci` the first (main) move at the position.
  public mutating func makeMain(_ uci: String, at position: ChessPosition) {
    let key = position.positionKey
    guard var list = positions[key], let index = list.firstIndex(where: { $0.uci == uci }) else { return }
    list.insert(list.remove(at: index), at: 0)
    positions[key] = list
  }

  /// Adds every line of a PGN tree. Returns the number of new moves.
  @discardableResult
  public mutating func merge(_ tree: PGNTree) -> Int {
    var added = 0
    func walk(_ nodes: [PGNMoveNode], at position: ChessPosition) {
      for node in nodes {
        let isNew = !contains(node.move, at: position)
        guard add(node.move, at: position, note: LocalizedText(comments: node.comments)),
          let next = position.playing(node.move)
        else { continue }
        if isNew { added += 1 }
        walk(node.children, at: next)
      }
    }
    walk(tree.moves, at: tree.start)
    return added
  }

  /// Positions with repertoire moves that can be reached from the start, each once,
  /// in breadth-first order.
  public func reachablePositions(from start: ChessPosition = ChessPosition()) -> [ChessPosition] {
    var result: [ChessPosition] = []
    var seen: Set<String> = [start.positionKey]
    var queue = [start]
    var index = 0
    while index < queue.count {
      let position = queue[index]
      index += 1
      let list = moves(at: position)
      guard !list.isEmpty else { continue }
      result.append(position)
      for bookMove in list {
        guard let move = bookMove.move, let next = position.playing(move),
          seen.insert(next.positionKey).inserted
        else { continue }
        queue.append(next)
      }
    }
    return result
  }

  /// Positions where the owner has to find the move: one practice card each.
  public func cardPositions() -> [ChessPosition] {
    reachablePositions().filter { $0.sideToMove == side }
  }

  /// Drops positions that cannot be reached from the start.
  public mutating func prune() {
    let keys = Set(reachablePositions().map(\.positionKey))
    positions = positions.filter { keys.contains($0.key) }
  }
}

/// How often club players choose each move, from `Tools/build-popularity.py`.
public struct MovePopularity: Sendable {
  public struct Entry: Sendable, Hashable {
    public let uci: String
    public let count: Int
  }

  private let table: [String: [Entry]]

  /// Reads lines of `<position key>\t<uci>:<count> …`; lines starting with # are ignored.
  public init(tsv: String) {
    var table: [String: [Entry]] = [:]
    for line in tsv.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
      let parts = line.split(separator: "\t")
      guard parts.count == 2 else { continue }
      let entries = parts[1].split(separator: " ").compactMap { pair -> Entry? in
        let fields = pair.split(separator: ":")
        guard fields.count == 2, let count = Int(fields[1]) else { return nil }
        return Entry(uci: String(fields[0]), count: count)
      }
      if !entries.isEmpty { table[String(parts[0])] = entries }
    }
    self.table = table
  }

  public var positionCount: Int { table.count }

  /// Moves played in the position, most popular first.
  public func moves(at position: ChessPosition) -> [Entry] {
    table[position.positionKey] ?? []
  }

  /// Share (0…1) of games in which `uci` was played, or nil if the position is unknown.
  public func share(of uci: String, at position: ChessPosition) -> Double? {
    let entries = moves(at: position)
    let total = entries.reduce(0) { $0 + $1.count }
    guard total > 0 else { return nil }
    return Double(entries.first { $0.uci == uci }?.count ?? 0) / Double(total)
  }
}

/// One move of a practice line.
public struct DrillStep: Sendable {
  public let position: ChessPosition
  public let move: ChessMove
  /// English SAN of `move`.
  public let san: String
  /// The owner has to find this move; otherwise the app plays it.
  public let isOwnerMove: Bool
  /// Moves accepted as correct (all repertoire moves of the position).
  public let accepted: Set<String>
  /// The owner has never practised this position.
  public let isNew: Bool
  public let note: LocalizedText

  public var cardKey: String { position.positionKey }
}

/// Chooses practice lines: the opponent's replies follow the repertoire, weighted by how often
/// club players choose them, steering towards positions whose cards are due.
public struct PracticePlanner: Sendable {
  public let book: RepertoireBook
  public let cards: [String: CardState]
  public let popularity: MovePopularity?
  public let now: Date

  public init(book: RepertoireBook, cards: [String: CardState], popularity: MovePopularity?, now: Date) {
    self.book = book
    self.cards = cards
    self.popularity = popularity
    self.now = now
  }

  /// Number of cards due now and of positions never practised.
  public func counts() -> (due: Int, new: Int) {
    var due = 0
    var new = 0
    for position in book.cardPositions() {
      if let card = cards[position.positionKey] {
        if card.isDue(at: now) { due += 1 }
      } else {
        new += 1
      }
    }
    return (due, new)
  }

  /// The next line to practise, or nil if nothing is due (and `includeNew` finds nothing new).
  /// With `onlyDue` false any line may be chosen (free practice).
  public func nextLine(
    includeNew: Bool, onlyDue: Bool = true, using random: inout some RandomNumberGenerator
  ) -> [DrillStep]? {
    var memo: [String: Bool] = [:]

    func needsReview(_ position: ChessPosition, depth: Int) -> Bool {
      let key = position.positionKey
      if let known = memo[key] { return known }
      memo[key] = false
      let list = book.moves(at: position)
      var result = false
      if !list.isEmpty {
        if position.sideToMove == book.side {
          if let card = cards[key] { result = card.isDue(at: now) } else { result = includeNew }
        }
        if depth < 80 {
          for bookMove in list {
            guard let move = bookMove.move, let next = position.playing(move) else { continue }
            if needsReview(next, depth: depth + 1) { result = true }
          }
        }
      }
      memo[key] = result
      return result
    }

    let start = ChessPosition()
    if onlyDue, !needsReview(start, depth: 0) { return nil }

    var steps: [DrillStep] = []
    var position = start
    var seen: Set<String> = []
    while steps.count < 80, seen.insert(position.positionKey).inserted {
      let list = book.moves(at: position)
      guard !list.isEmpty else { break }
      let chosen: BookMove
      let isOwner = position.sideToMove == book.side
      if isOwner {
        chosen = list[0]
      } else {
        var candidates = list
        if onlyDue {
          let needed = list.filter { bookMove in
            guard let move = bookMove.move, let next = position.playing(move) else { return false }
            return needsReview(next, depth: 1)
          }
          if !needed.isEmpty { candidates = needed }
        }
        chosen = candidates[Self.weightedIndex(weights(for: candidates, at: position), using: &random)]
      }
      guard let move = chosen.move, let next = position.playing(move) else { break }
      steps.append(
        DrillStep(
          position: position, move: move, san: chosen.san, isOwnerMove: isOwner,
          accepted: isOwner ? Set(list.map(\.uci)) : [chosen.uci],
          isNew: isOwner && cards[position.positionKey] == nil, note: chosen.note))
      position = next
    }
    guard steps.contains(where: \.isOwnerMove) else { return nil }
    return steps
  }

  /// Popularity weights of replies; unknown or rare replies still come up now and then.
  func weights(for moves: [BookMove], at position: ChessPosition) -> [Double] {
    let entries = popularity?.moves(at: position) ?? []
    let total = Double(entries.reduce(0) { $0 + $1.count })
    guard total > 0 else { return moves.map { _ in 1 } }
    return moves.map { bookMove in
      let count = Double(entries.first { $0.uci == bookMove.uci }?.count ?? 0)
      return max(count / total, 0.03)
    }
  }

  static func weightedIndex(_ weights: [Double], using random: inout some RandomNumberGenerator) -> Int {
    let total = weights.reduce(0, +)
    guard total > 0 else { return 0 }
    var value = Double.random(in: 0..<total, using: &random)
    for (index, weight) in weights.enumerated() {
      if value < weight { return index }
      value -= weight
    }
    return weights.count - 1
  }
}

/// Where a game left the repertoire.
public enum RepertoireDeviation: Sendable, Equatable {
  /// The owner played a move that is not in the repertoire.
  case ownerLeft(ply: Int, played: String, expected: [String])
  /// The opponent played a move the repertoire has no answer for.
  case opponentLeft(ply: Int, played: String)
  /// The game followed the repertoire to its end (or the game ended).
  case followed(plies: Int)
}

public enum RepertoireCheck {
  /// Compares a game from the standard start position with the repertoire.
  /// Returns the deviation and the position before the deviating move.
  public static func check(book: RepertoireBook, moves: [ChessMove]) -> (RepertoireDeviation, ChessPosition) {
    var position = ChessPosition()
    for (ply, move) in moves.enumerated() {
      let list = book.moves(at: position)
      if list.isEmpty { return (.followed(plies: ply), position) }
      if !list.contains(where: { $0.uci == move.uci }) {
        var next = position
        let played = next.play(move)?.san ?? move.uci
        if position.sideToMove == book.side {
          return (.ownerLeft(ply: ply, played: played, expected: list.map(\.san)), position)
        }
        return (.opponentLeft(ply: ply, played: played), position)
      }
      guard let next = position.playing(move) else { break }
      position = next
    }
    return (.followed(plies: moves.count), position)
  }
}

/// Picks moves for a simple training bot from engine lines: the stronger the bot, the more
/// often it picks the best move. Used for Play-out until the human-like bots arrive.
public enum BotPlayer {
  /// `candidates` are engine lines with scores from the bot's point of view.
  public static func pick(
    _ candidates: [(uci: String, score: EngineScore)], elo: Int, using random: inout some RandomNumberGenerator
  ) -> String? {
    guard !candidates.isEmpty else { return nil }
    let expected = candidates.map { $0.score.expectedScore }
    let best = expected.max() ?? 0
    let temperature = max(0.015, Double(2600 - elo) / 12_000)
    let weights = expected.map { exp(-(best - $0) / temperature) }
    return candidates[PracticePlanner.weightedIndex(weights, using: &random)].uci
  }
}
