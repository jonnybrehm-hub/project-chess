import Foundation

/// A move in a PGN move tree, with its comments and continuations.
public struct PGNMoveNode: Sendable, Hashable {
  public var move: ChessMove
  /// English SAN as produced by `ChessPosition`.
  public var san: String
  /// Comments written after the move.
  public var comments: [String]
  /// Continuations; the first one is the main line.
  public var children: [PGNMoveNode]
}

/// One game of a PGN file with all its variations.
public struct PGNTree: Sendable {
  public var tags: [String: String] = [:]
  public var start = ChessPosition()
  /// Comments before the first move.
  public var startComments: [String] = []
  /// First moves; the first one is the main line.
  public var moves: [PGNMoveNode] = []
  /// Set if a move could not be read. Everything before it is kept.
  public var error: String?

  public var startsFromStandardPosition: Bool { start.positionKey == ChessPosition().positionKey }

  /// Every line from the start to the end of a variation, main line first.
  public var lines: [[PGNMoveNode]] {
    var result: [[PGNMoveNode]] = []
    func walk(_ nodes: [PGNMoveNode], prefix: [PGNMoveNode]) {
      for node in nodes {
        let line = prefix + [node]
        if node.children.isEmpty {
          result.append(line)
        } else {
          walk(node.children, prefix: line)
        }
      }
    }
    walk(moves, prefix: [])
    return result
  }
}

/// Reads PGN including variations (`( … )`) and comments, e.g. opening repertoires.
public enum PGNTreeParser {
  private enum Token {
    case tag(String, String)
    case comment(String)
    case open, close
    case move(String)
    case result
  }

  /// Mutable node used while building the tree.
  private final class Node {
    let move: ChessMove
    let san: String
    var comments: [String] = []
    var children: [Node] = []

    init(move: ChessMove, san: String) {
      self.move = move
      self.san = san
    }

    func child(for move: ChessMove, san: String) -> Node {
      if let existing = children.first(where: { $0.move == move }) { return existing }
      let node = Node(move: move, san: san)
      children.append(node)
      return node
    }

    var value: PGNMoveNode {
      PGNMoveNode(move: move, san: san, comments: comments, children: children.map(\.value))
    }
  }

  /// The state of one (sub)line while parsing.
  private struct Line {
    /// Node whose children receive the next move (the root holds the first moves).
    var parent: Node
    /// The last move of this line; a variation is an alternative to it.
    var last: Node?
    var beforeLast: ChessPosition
    var position: ChessPosition
  }

  public static func parse(_ text: String) -> [PGNTree] {
    var trees: [PGNTree] = []
    var tags: [String: String] = [:]
    var tokens: [Token] = []

    func finish() {
      if !tags.isEmpty || !tokens.isEmpty { trees.append(build(tags: tags, tokens: tokens)) }
      tags = [:]
      tokens = []
    }

    for token in tokenize(text) {
      switch token {
      case .tag(let name, let value):
        if !tokens.isEmpty { finish() }
        tags[name] = value
      case .result:
        finish()
      default:
        tokens.append(token)
      }
    }
    finish()
    return trees
  }

  private static func build(tags: [String: String], tokens: [Token]) -> PGNTree {
    var tree = PGNTree()
    tree.tags = tags
    if let fen = tags["FEN"] {
      guard let start = ChessPosition(fen: fen) else {
        tree.error = "Invalid FEN tag"
        return tree
      }
      tree.start = start
    }

    let root = Node(move: ChessMove(from: Square(index: 0), to: Square(index: 0)), san: "")
    var line = Line(parent: root, last: nil, beforeLast: tree.start, position: tree.start)
    var stack: [Line] = []
    var pendingComments: [String] = []
    // Depth of variations being skipped after an unreadable move (0 = reading).
    var skipDepth = 0

    for token in tokens {
      if skipDepth > 0 {
        switch token {
        case .open: skipDepth += 1
        case .close:
          skipDepth -= 1
          if skipDepth == 0, let saved = stack.popLast() { line = saved }
        default: break
        }
        continue
      }
      switch token {
      case .move(let san):
        var next = line.position
        guard let move = line.position.move(fromSAN: san), let played = next.play(move) else {
          if tree.error == nil { tree.error = "Illegal move \(san)" }
          // Skip the rest of this variation; in the main line, stop reading.
          if stack.isEmpty {
            tree.moves = root.children.map(\.value)
            return tree
          }
          skipDepth = 1
          continue
        }
        let node = (line.last ?? line.parent).child(for: move, san: played.san)
        node.comments += pendingComments
        pendingComments = []
        line = Line(parent: line.last ?? line.parent, last: node, beforeLast: line.position, position: next)
      case .comment(let text):
        if let last = line.last {
          last.comments.append(text)
        } else if stack.isEmpty, root.children.isEmpty {
          tree.startComments.append(text)
        } else {
          pendingComments.append(text)
        }
      case .open:
        guard line.last != nil else {
          skipDepth = 1
          stack.append(line)
          continue
        }
        stack.append(line)
        line = Line(parent: line.parent, last: nil, beforeLast: line.beforeLast, position: line.beforeLast)
      case .close:
        pendingComments = []
        if let saved = stack.popLast() { line = saved }
      case .tag, .result:
        break
      }
    }
    tree.moves = root.children.map(\.value)
    return tree
  }

  private static func tokenize(_ text: String) -> [Token] {
    var tokens: [Token] = []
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
        while i < chars.count, !chars[i].isNewline { i += 1 }
      case "[":
        var j = i + 1
        var name = ""
        while j < chars.count, !chars[j].isWhitespace, chars[j] != "\"", chars[j] != "]" {
          name.append(chars[j])
          j += 1
        }
        while j < chars.count, chars[j] != "\"", chars[j] != "]" { j += 1 }
        var value = ""
        if j < chars.count, chars[j] == "\"" {
          j += 1
          while j < chars.count, chars[j] != "\"" {
            if chars[j] == "\\", j + 1 < chars.count { j += 1 }
            value.append(chars[j])
            j += 1
          }
        }
        while j < chars.count, chars[j] != "]", !chars[j].isNewline { j += 1 }
        if !name.isEmpty { tokens.append(.tag(name, value)) }
        i = j + 1
      case "{":
        var j = i + 1
        while j < chars.count, chars[j] != "}" { j += 1 }
        let comment = String(chars[min(i + 1, chars.count)..<min(j, chars.count)])
          .split(whereSeparator: \.isNewline).joined(separator: " ")
          .trimmingCharacters(in: .whitespaces)
        if !comment.isEmpty { tokens.append(.comment(comment)) }
        i = j + 1
      case "(":
        tokens.append(.open)
        i += 1
      case ")":
        tokens.append(.close)
        i += 1
      case "$":
        i += 1
        while i < chars.count, chars[i].isNumber { i += 1 }
      default:
        var j = i
        while j < chars.count, !chars[j].isWhitespace, !"{}()[];$".contains(chars[j]) { j += 1 }
        let word = String(chars[i..<j])
        i = max(j, i + 1)
        if ["1-0", "0-1", "1/2-1/2", "*"].contains(word) {
          tokens.append(.result)
        } else if let san = moveToken(word) {
          tokens.append(.move(san))
        }
      }
    }
    return tokens
  }

  /// Strips move numbers and annotation marks; nil for tokens that are not moves.
  private static func moveToken(_ word: String) -> String? {
    var text = Substring(word)
    let digits = text.prefix { $0.isNumber }
    if !digits.isEmpty, text.dropFirst(digits.count).first == "." {
      text = text.dropFirst(digits.count).drop { $0 == "." }
    }
    text = text.drop { $0 == "…" }
    while let last = text.last, last == "!" || last == "?" { text = text.dropLast() }
    let san = String(text)
    if san.isEmpty || san == "e.p." || san == "ep" || san == "--" { return nil }
    return san
  }
}

/// Text in several languages, e.g. comments written as `{en: …} {de: …}`.
public struct LocalizedText: Sendable, Hashable, Codable {
  /// Language code → text. The empty code holds text without a language prefix.
  public var texts: [String: String]

  public init(_ texts: [String: String] = [:]) {
    self.texts = texts
  }

  /// Reads comments; `en: …` and `de: …` set one language, other text counts for all.
  public init(comments: [String]) {
    var texts: [String: String] = [:]
    for comment in comments {
      var language = ""
      var body = Substring(comment)
      if let prefix = ["en:", "de:"].first(where: { comment.hasPrefix($0) }) {
        language = String(prefix.dropLast())
        body = comment.dropFirst(3)
      }
      let trimmed = body.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else { continue }
      texts[language] = texts[language].map { $0 + " " + trimmed } ?? trimmed
    }
    self.texts = texts
  }

  public var isEmpty: Bool { texts.isEmpty }

  /// The text for `language`, falling back to text without a language, then English.
  public func text(for language: String) -> String? {
    texts[language] ?? texts[""] ?? texts["en"] ?? texts.values.first
  }

  /// Adds the texts of `other` where this one has none.
  public mutating func merge(_ other: LocalizedText) {
    texts.merge(other.texts) { mine, _ in mine }
  }
}
