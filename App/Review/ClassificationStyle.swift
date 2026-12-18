import ChessCore
import SwiftUI

extension MoveClass {
  var color: Color {
    switch self {
    case .brilliant: Color(hex: 0x1BACA6)
    case .great: Color(hex: 0x5C8BB0)
    case .best: Color(hex: 0x81B64C)
    case .excellent: Color(hex: 0x96BC4B)
    case .good: Color(hex: 0x95B776)
    case .book: Color(hex: 0xA88865)
    case .forced: Color(hex: 0x97A1A8)
    case .inaccuracy: Color(hex: 0xF7C631)
    case .mistake: Color(hex: 0xFFA459)
    case .miss: Color(hex: 0xFF7769)
    case .blunder: Color(hex: 0xFA412D)
    }
  }

  /// Annotation symbol for the badge, if the class has one.
  var annotation: String? {
    switch self {
    case .brilliant: "!!"
    case .great: "!"
    case .inaccuracy: "?!"
    case .mistake: "?"
    case .blunder: "??"
    default: nil
    }
  }

  /// SF Symbol for classes without an annotation.
  var symbolName: String {
    switch self {
    case .best: "star.fill"
    case .excellent: "hand.thumbsup.fill"
    case .good: "checkmark"
    case .book: "book.fill"
    case .forced: "arrow.right"
    case .miss: "xmark"
    default: "circle"
    }
  }

  var title: LocalizedStringKey {
    switch self {
    case .brilliant: "Brilliant"
    case .great: "Great move"
    case .best: "Best move"
    case .excellent: "Excellent"
    case .good: "Good"
    case .book: "Book move"
    case .forced: "Forced"
    case .inaccuracy: "Inaccuracy"
    case .mistake: "Mistake"
    case .miss: "Miss"
    case .blunder: "Blunder"
    }
  }

  /// Classes worth marking in move lists and the evaluation graph.
  var isNotable: Bool {
    switch self {
    case .brilliant, .great, .inaccuracy, .mistake, .miss, .blunder: true
    default: false
    }
  }

  /// Order for summaries: best to worst.
  static let reportOrder: [MoveClass] = [
    .brilliant, .great, .best, .excellent, .good, .book, .forced, .inaccuracy, .mistake, .miss, .blunder,
  ]
}

/// Round colored badge with the class symbol, like on chess.com.
struct ClassificationBadge: View {
  let classification: MoveClass
  var size: CGFloat = 18

  var body: some View {
    ZStack {
      Circle().fill(classification.color)
      if let annotation = classification.annotation {
        Text(verbatim: annotation)
          .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
          .minimumScaleFactor(0.5)
          .foregroundStyle(.white)
      } else {
        Image(systemName: classification.symbolName)
          .font(.system(size: size * 0.48, weight: .bold))
          .foregroundStyle(.white)
      }
    }
    .frame(width: size, height: size)
    .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: max(1, size / 14)))
    .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
    .accessibilityElement()
    .accessibilityLabel(Text(classification.title))
  }
}

extension TimeClass {
  var title: LocalizedStringKey {
    switch self {
    case .bullet: "Bullet"
    case .blitz: "Blitz"
    case .rapid: "Rapid"
    case .daily: "Daily"
    case .unknown: "Other"
    }
  }

  var symbolName: String {
    switch self {
    case .bullet: "hare.fill"
    case .blitz: "bolt.fill"
    case .rapid: "timer"
    case .daily: "sun.max.fill"
    case .unknown: "questionmark.circle"
    }
  }
}

extension Termination {
  var title: LocalizedStringKey {
    switch self {
    case .checkmate: "Checkmate"
    case .resignation: "Resignation"
    case .timeout: "Time"
    case .abandoned: "Abandoned"
    case .agreement: "Agreement"
    case .repetition: "Repetition"
    case .stalemate: "Stalemate"
    case .insufficientMaterial: "Insufficient material"
    case .fiftyMoves: "Fifty-move rule"
    case .timeoutVsInsufficient: "Time vs. insufficient material"
    }
  }
}
