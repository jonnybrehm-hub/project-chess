import Foundation

/// One game read from PGN text. Variations are skipped; only the main line is kept.
public struct PGNGame: Sendable {
  public var tags: [String: String] = [:]
  public var start = ChessPosition()
  public var moves: [ChessMove] = []
  /// English SAN of each move, as produced by `ChessPosition`.
  public var sans: [String] = []
  /// Remaining clock time in seconds after each move, from `[%clk h:mm:ss]` comments.
  public var clocks: [Double?] = []
  /// `1-0`, `0-1`, `1/2-1/2` or `*`.
  public var result = "*"
  /// Set if the move text contained an illegal or unreadable move. Moves before it are kept.
  public var error: String?

  public var startsFromStandardPosition: Bool { start.positionKey == ChessPosition().positionKey }
}

public enum PGNParser {
  private static let results: Set<String> = ["1-0", "0-1", "1/2-1/2", "*"]

  /// Reads every game in `text`.
  public static func parse(_ text: String) -> [PGNGame] {
    var games: [PGNGame] = []
    var tags: [String: String] = [:]
    var tokens: [String] = []
    var clocks: [Int: Double] = [:]
    var resultToken: String?

    func finishGame() {
      if !tags.isEmpty || !tokens.isEmpty {
        games.append(makeGame(tags: tags, tokens: tokens, clocks: clocks, resultToken: resultToken))
      }
      tags = [:]
      tokens = []
      clocks = [:]
      resultToken = nil
    }

    let chars = Array(text)
    var i = 0
    var atLineStart = true
    while i < chars.count {
      let c = chars[i]
      if c.isNewline {
        atLineStart = true
        i += 1
        continue
      }
      let lineStart = atLineStart
      atLineStart = false

      switch c {
      case _ where c.isWhitespace:
        i += 1
      case "%" where lineStart, ";":
        // Escape line or rest-of-line comment.
        while i < chars.count, !chars[i].isNewline { i += 1 }
      case "[":
        // A tag pair after move text starts the next game.
        if !tokens.isEmpty || resultToken != nil { finishGame() }
        let (name, value, next) = readTag(chars, from: i)
        if let name { tags[name] = value }
        i = next
      case "{":
        var j = i + 1
        while j < chars.count, chars[j] != "}" { j += 1 }
        let comment = String(chars[min(i + 1, chars.count)..<min(j, chars.count)])
        if !tokens.isEmpty, let clock = clockSeconds(in: comment) {
          clocks[tokens.count - 1] = clock
        }
        i = j + 1
      case "(":
        i = skipVariation(chars, from: i)
      case "$":
        i += 1
        while i < chars.count, chars[i].isNumber { i += 1 }
      default:
        var j = i
        while j < chars.count, !chars[j].isWhitespace, !"{}()[];$".contains(chars[j]) { j += 1 }
        let word = String(chars[i..<j])
        i = max(j, i + 1)
        if results.contains(word) {
          resultToken = word
          finishGame()
        } else if let san = moveToken(word) {
          tokens.append(san)
        }
      }
    }
    finishGame()
    return games
  }

  // MARK: - Helpers

  private static func makeGame(
    tags: [String: String], tokens: [String], clocks: [Int: Double], resultToken: String?
  ) -> PGNGame {
    var game = PGNGame()
    game.tags = tags
    if let fen = tags["FEN"] {
      guard let start = ChessPosition(fen: fen) else {
        game.error = "Invalid FEN tag"
        return game
      }
      game.start = start
    }
    var position = game.start
    for (index, san) in tokens.enumerated() {
      guard let move = position.move(fromSAN: san), let played = position.play(move) else {
        game.error = "Illegal move \(san) at ply \(index + 1)"
        break
      }
      game.moves.append(move)
      game.sans.append(played.san)
      game.clocks.append(clocks[index])
    }
    game.result = resultToken ?? tags["Result"].flatMap { results.contains($0) ? $0 : nil } ?? "*"
    return game
  }

  /// Strips move numbers (`12.`, `12...`, `12.Nf3`) and returns the SAN, or nil for non-moves.
  private static func moveToken(_ word: String) -> String? {
    var text = Substring(word)
    let digits = text.prefix { $0.isNumber }
    if !digits.isEmpty, text.dropFirst(digits.count).first == "." {
      text = text.dropFirst(digits.count).drop { $0 == "." }
    }
    // Some sources use "…" for black move numbers.
    text = text.drop { $0 == "…" }
    let san = String(text)
    if san.isEmpty || san == "e.p." || san == "ep" || san == "--" { return nil }
    return san
  }

  private static func readTag(_ chars: [Character], from start: Int) -> (String?, String, Int) {
    var i = start + 1
    while i < chars.count, chars[i].isWhitespace { i += 1 }
    var name = ""
    while i < chars.count, !chars[i].isWhitespace, chars[i] != "\"", chars[i] != "]" {
      name.append(chars[i])
      i += 1
    }
    while i < chars.count, chars[i] != "\"", chars[i] != "]" { i += 1 }
    var value = ""
    if i < chars.count, chars[i] == "\"" {
      i += 1
      while i < chars.count, chars[i] != "\"" {
        if chars[i] == "\\", i + 1 < chars.count { i += 1 }
        value.append(chars[i])
        i += 1
      }
    }
    while i < chars.count, chars[i] != "]", !chars[i].isNewline { i += 1 }
    return (name.isEmpty ? nil : name, value, i + 1)
  }

  private static func skipVariation(_ chars: [Character], from start: Int) -> Int {
    var depth = 0
    var i = start
    while i < chars.count {
      switch chars[i] {
      case "(": depth += 1
      case ")":
        depth -= 1
        if depth == 0 { return i + 1 }
      case "{":
        while i < chars.count, chars[i] != "}" { i += 1 }
      default: break
      }
      i += 1
    }
    return i
  }

  /// Seconds from a `[%clk 0:04:53.6]` command inside a comment.
  static func clockSeconds(in comment: String) -> Double? {
    guard let range = comment.range(of: "[%clk ") else { return nil }
    let rest = comment[range.upperBound...].prefix { $0 != "]" }
    let parts = rest.trimmingCharacters(in: .whitespaces).split(separator: ":")
    guard (1...3).contains(parts.count) else { return nil }
    var seconds = 0.0
    for part in parts {
      guard let value = Double(part) else { return nil }
      seconds = seconds * 60 + value
    }
    return seconds
  }
}
