import Foundation

public enum TimeClass: String, Sendable, Codable, CaseIterable {
  case bullet, blitz, rapid, daily, unknown

  /// Classifies a PGN `TimeControl` tag such as `180+2` (estimated duration: base + 40 × increment).
  public init(timeControl: String?) {
    guard let timeControl, !timeControl.isEmpty, timeControl != "-", timeControl != "?" else {
      self = .unknown
      return
    }
    if timeControl.contains("/") {
      self = .daily
      return
    }
    let parts = timeControl.split(separator: "+").compactMap { Int($0) }
    guard let base = parts.first else {
      self = .unknown
      return
    }
    let estimate = base + 40 * (parts.count > 1 ? parts[1] : 0)
    self = estimate < 180 ? .bullet : estimate < 600 ? .blitz : .rapid
  }
}

/// How a game ended, as reported by chess.com or a PGN `Termination` tag.
public enum Termination: String, Sendable, Codable, CaseIterable {
  case checkmate, resignation, timeout, abandoned, agreement, repetition, stalemate,
    insufficientMaterial, fiftyMoves, timeoutVsInsufficient

  /// chess.com result codes of the losing side or of a draw.
  init?(chessComCode code: String) {
    switch code {
    case "checkmated": self = .checkmate
    case "resigned": self = .resignation
    case "timeout": self = .timeout
    case "abandoned": self = .abandoned
    case "agreed": self = .agreement
    case "repetition": self = .repetition
    case "stalemate": self = .stalemate
    case "insufficient": self = .insufficientMaterial
    case "50move": self = .fiftyMoves
    case "timevsinsufficient": self = .timeoutVsInsufficient
    default: return nil
    }
  }

  /// Reads texts like "Hikaru won by resignation" or "Normal".
  init?(pgnText text: String) {
    let lower = text.lowercased()
    if lower.contains("checkmate") {
      self = .checkmate
    } else if lower.contains("resign") {
      self = .resignation
    } else if lower.contains("insufficient") && lower.contains("time") {
      self = .timeoutVsInsufficient
    } else if lower.contains("time") {
      self = .timeout
    } else if lower.contains("abandon") {
      self = .abandoned
    } else if lower.contains("agreement") {
      self = .agreement
    } else if lower.contains("repetition") {
      self = .repetition
    } else if lower.contains("stalemate") {
      self = .stalemate
    } else if lower.contains("insufficient") {
      self = .insufficientMaterial
    } else if lower.contains("50") || lower.contains("fifty") {
      self = .fiftyMoves
    } else {
      return nil
    }
  }
}

/// An imported game, ready to be stored. Created from chess.com data or pasted PGN.
public struct GameRecord: Sendable, Identifiable, Hashable {
  public enum Source: String, Sendable, Codable {
    case chessCom, pgn
  }

  public var id: String
  public var source: Source
  public var url: String?
  public var white: String
  public var black: String
  public var whiteElo: Int?
  public var blackElo: Int?
  /// `1-0`, `0-1`, `1/2-1/2` or `*`.
  public var result: String
  public var termination: Termination?
  public var timeClass: TimeClass
  public var timeControl: String?
  public var date: Date
  /// nil for the standard starting position.
  public var startFEN: String?
  public var moves: [ChessMove]
  public var clocks: [Double?]
  public var opening: Opening?
  public var bookPlies: Int

  public var startPosition: ChessPosition {
    startFEN.flatMap(ChessPosition.init(fen:)) ?? ChessPosition()
  }

  /// The winner, or nil for draws and unfinished games.
  public var winner: Side? {
    switch result {
    case "1-0": .white
    case "0-1": .black
    default: nil
    }
  }

  /// Builds records from PGN text (any number of games). Games without moves are skipped.
  public static func fromPGN(_ text: String, book: OpeningBook?) -> [GameRecord] {
    PGNParser.parse(text).compactMap { game in
      guard !game.moves.isEmpty else { return nil }
      return GameRecord(pgn: game, source: .pgn, book: book)
    }
  }

  init(pgn game: PGNGame, source: Source, book: OpeningBook?) {
    let tags = game.tags
    let moveText = game.moves.map(\.uci).joined(separator: " ")
    let white = tags["White"] ?? "?"
    let black = tags["Black"] ?? "?"
    let date = Self.date(from: tags) ?? Date()

    id = Self.chessComID(fromLink: tags["Link"])
      ?? "pgn-" + Self.fnv1a("\(white)|\(black)|\(tags["Date"] ?? "")|\(game.start.fen)|\(moveText)")
    self.source = source
    url = tags["Link"] ?? tags["Site"].flatMap { $0.hasPrefix("http") ? $0 : nil }
    self.white = white
    self.black = black
    whiteElo = tags["WhiteElo"].flatMap { Int($0) }
    blackElo = tags["BlackElo"].flatMap { Int($0) }
    result = game.result
    termination = tags["Termination"].flatMap { Termination(pgnText: $0) }
    timeControl = tags["TimeControl"]
    timeClass = TimeClass(timeControl: tags["TimeControl"])
    self.date = date
    startFEN = game.startsFromStandardPosition ? nil : game.start.fen
    moves = game.moves
    clocks = game.clocks
    let match = book?.match(start: game.start, moves: game.moves)
    opening = match?.opening
    bookPlies = match?.bookPlies ?? 0
  }

  // MARK: - Helpers

  /// chess.com links end with the game's UUID, which is also the id the API uses.
  static func chessComID(fromLink link: String?) -> String? {
    guard let link, link.contains("chess.com"),
      let last = link.split(separator: "/").last,
      last.count == 36, last.filter({ $0 == "-" }).count == 4
    else { return nil }
    return String(last)
  }

  private static func date(from tags: [String: String]) -> Date? {
    let day = tags["UTCDate"] ?? tags["Date"] ?? tags["EndDate"]
    guard let day, !day.contains("?") else { return nil }
    let time = tags["UTCTime"] ?? tags["EndTime"] ?? "12:00:00"
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy.MM.dd HH:mm:ss"
    return formatter.date(from: "\(day) \(time)")
  }

  /// Stable 64-bit FNV-1a hash as hex, so pasting the same game twice gives the same id.
  static func fnv1a(_ text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01B3
    }
    return String(hash, radix: 16)
  }
}

/// Reads the public chess.com API (https://www.chess.com/news/view/published-data-api).
public enum ChessCom {
  public static let userAgent = "ProjectChess/0.2 (personal training app; iOS)"

  public static func archivesURL(username: String) -> URL? {
    let name = username.trimmingCharacters(in: .whitespaces).lowercased()
    guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else {
      return nil
    }
    return URL(string: "https://api.chess.com/pub/player/\(name)/games/archives")
  }

  /// Monthly archive URLs, oldest first.
  public static func archiveURLs(from data: Data) throws -> [URL] {
    struct Archives: Decodable { let archives: [String] }
    return try JSONDecoder().decode(Archives.self, from: data).archives.compactMap(URL.init(string:))
  }

  /// Standard-chess games of one monthly archive. Variants and aborted games are skipped.
  public static func games(fromArchive data: Data, book: OpeningBook?) throws -> [GameRecord] {
    struct Player: Decodable {
      let rating: Int?
      let result: String?
      let username: String?
    }
    struct Game: Decodable {
      let url: String?
      let pgn: String?
      let timeControl: String?
      let endTime: Double?
      let uuid: String?
      let timeClass: String?
      let rules: String?
      let white: Player
      let black: Player
    }
    struct Archive: Decodable { let games: [Game] }

    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let archive = try decoder.decode(Archive.self, from: data)

    return archive.games.compactMap { game in
      guard game.rules == nil || game.rules == "chess",
        game.white.result != "aborted", game.black.result != "aborted",
        let pgn = game.pgn, let parsed = PGNParser.parse(pgn).first, !parsed.moves.isEmpty
      else { return nil }

      var record = GameRecord(pgn: parsed, source: .chessCom, book: book)
      if let uuid = game.uuid { record.id = uuid }
      record.url = game.url ?? record.url
      record.white = game.white.username ?? record.white
      record.black = game.black.username ?? record.black
      record.whiteElo = game.white.rating ?? record.whiteElo
      record.blackElo = game.black.rating ?? record.blackElo
      if let endTime = game.endTime { record.date = Date(timeIntervalSince1970: endTime) }
      record.timeControl = game.timeControl ?? record.timeControl
      if let timeClass = game.timeClass.flatMap(TimeClass.init(rawValue:)) { record.timeClass = timeClass }
      let codes = [game.white.result, game.black.result].compactMap { $0 }.filter { $0 != "win" }
      if let termination = codes.lazy.compactMap(Termination.init(chessComCode:)).first {
        record.termination = termination
      }
      return record
    }
  }
}
