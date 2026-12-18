import Charts
import ChessCore
import SwiftUI
import UIKit

/// Name, rating, accuracy and clock of one player above or below the board.
struct PlayerBar: View {
  let name: String
  let elo: Int?
  let side: Side
  let accuracy: Double?
  let clock: Double?

  var body: some View {
    HStack(spacing: 8) {
      Circle()
        .fill(side == .white ? Color(white: 0.95) : Color(white: 0.15))
        .overlay(Circle().stroke(Color.secondary.opacity(0.6), lineWidth: 0.5))
        .frame(width: 12, height: 12)
      Text(verbatim: name)
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
      if let elo {
        Text(verbatim: "(\(elo))")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 4)
      if let accuracy {
        Text(verbatim: String(format: "%.1f %%", accuracy))
          .font(.caption.weight(.semibold).monospacedDigit())
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(Color.accentColor.opacity(0.2)))
      }
      if let clock {
        Text(verbatim: Self.format(clock))
          .font(.caption.monospacedDigit())
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(RoundedRectangle(cornerRadius: 4).fill(Color(.tertiarySystemFill)))
      }
    }
    .padding(.horizontal, 12)
    .frame(height: 22)
  }

  static func format(_ seconds: Double) -> String {
    let total = Int(seconds)
    if total >= 3600 { return String(format: "%ld:%02ld:%02ld", total / 3600, total / 60 % 60, total % 60) }
    if seconds < 20 { return String(format: "%ld:%04.1f", total / 60, seconds.truncatingRemainder(dividingBy: 60)) }
    return String(format: "%ld:%02ld", total / 60, total % 60)
  }
}

/// White's winning chances over the game; tap or drag to jump to a move.
struct EvalGraph: View {
  let winChances: [Double]
  let moves: [MoveReview]
  let index: Int
  let onSelect: (Int) -> Void

  var body: some View {
    Chart {
      ForEach(Array(winChances.enumerated()), id: \.offset) { ply, value in
        AreaMark(x: .value("Move", ply), yStart: .value("Base", 0.0), yEnd: .value("White", value))
          .foregroundStyle(Color(white: 0.93))
          .interpolationMethod(.monotone)
      }
      RuleMark(y: .value("Even", 0.5))
        .foregroundStyle(Color.gray.opacity(0.6))
        .lineStyle(StrokeStyle(lineWidth: 0.5))
      ForEach(moves.filter { $0.classification.isNotable }) { review in
        PointMark(x: .value("Move", review.ply + 1), y: .value("White", winChances[review.ply + 1]))
          .foregroundStyle(review.classification.color)
          .symbolSize(30)
      }
      RuleMark(x: .value("Current", index))
        .foregroundStyle(Color.accentColor)
        .lineStyle(StrokeStyle(lineWidth: 1.5))
    }
    .chartXScale(domain: 0...max(1, winChances.count - 1))
    .chartYScale(domain: 0.0...1.0)
    .chartXAxis(.hidden)
    .chartYAxis(.hidden)
    .chartLegend(.hidden)
    .chartPlotStyle { plot in plot.background(Color(white: 0.3)) }
    .clipShape(RoundedRectangle(cornerRadius: 6))
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Rectangle()
          .fill(.clear)
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { value in
              guard let frame = proxy.plotFrame else { return }
              let plot = geometry[frame]
              let fraction = Double((value.location.x - plot.minX) / max(1, plot.width))
              let ply = Int((fraction * Double(winChances.count - 1)).rounded())
              onSelect(max(0, min(winChances.count - 1, ply)))
            })
      }
    }
    .accessibilityLabel(Text("Evaluation graph"))
  }
}

/// Explains the move that led to the shown position.
struct MoveCard: View {
  let review: MoveReview
  let moveNumber: String
  let notation: NotationStyle
  let opening: Opening?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        ClassificationBadge(classification: review.classification, size: 22)
        Text(verbatim: "\(moveNumber) \(SANFormatter.format(review.played.san, style: notation))")
          .font(.headline)
        Text(review.classification.title)
          .font(.headline)
          .foregroundStyle(review.classification.color)
        Spacer(minLength: 4)
        Text(verbatim: "\(review.scoreBefore.displayText) → \(review.scoreAfter.displayText)")
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      ForEach(Array(ReviewText.lines(for: review, notation: notation, opening: opening).enumerated()), id: \.offset) {
        $0.element
          .font(.subheadline)
          .fixedSize(horizontal: false, vertical: true)
      }
      if showsBestLine, !review.bestLine.isEmpty {
        Text("Best line: \(numberedBestLine)")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
  }

  private var showsBestLine: Bool {
    switch review.classification {
    case .good, .excellent, .inaccuracy, .mistake, .miss, .blunder: true
    default: false
    }
  }

  private var numberedBestLine: String {
    var number = Int(moveNumber.filter(\.isNumber)) ?? 1
    var whiteToMove = review.side == .white
    var parts: [String] = []
    for (i, san) in review.bestLine.enumerated() {
      let shown = SANFormatter.format(san, style: notation)
      if whiteToMove {
        parts.append("\(number). \(shown)")
      } else {
        parts.append(i == 0 ? "\(moveNumber) \(shown)" : shown)
        number += 1
      }
      whiteToMove.toggle()
    }
    return parts.joined(separator: " ")
  }
}

/// Plain-language explanations for move classifications.
enum ReviewText {
  static func lines(for review: MoveReview, notation: NotationStyle, opening: Opening?) -> [Text] {
    let best = review.bestLine.first.map { SANFormatter.format($0, style: notation) } ?? ""
    let reply = review.replyLine.first.map { SANFormatter.format($0, style: notation) } ?? ""
    var lines: [Text] = []
    switch review.classification {
    case .brilliant:
      lines.append(Text("A brilliant sacrifice: giving up material here is the strongest move."))
    case .great:
      lines.append(Text("The only good move in this position – well found!"))
    case .best:
      lines.append(Text("The engine's top choice."))
    case .excellent:
      lines.append(best.isEmpty ? Text("Almost as strong as the best move.") : Text("Almost as strong as the best move, \(best)."))
    case .good:
      lines.append(best.isEmpty ? Text("A solid move.") : Text("A solid move, but \(best) was stronger."))
    case .book:
      if let opening {
        lines.append(Text("Opening theory: \(opening.name)"))
      } else {
        lines.append(Text("A well-known opening move."))
      }
    case .forced:
      lines.append(Text("The only legal move."))
    case .inaccuracy, .mistake, .miss, .blunder:
      if review.classification == .miss {
        lines.append(Text("The previous move was a mistake, but this one lets the chance slip."))
      }
      if let insight = insightText(review.insight, best: best, reply: reply) { lines.append(insight) }
      if !best.isEmpty { lines.append(Text("Better was \(best).")) }
    }
    return lines
  }

  private static func insightText(_ insight: MoveInsight, best: String, reply: String) -> Text? {
    switch insight {
    case .none, .sacrifice:
      return nil
    case .allowsMate(let n):
      return n == 1 ? Text("This allows mate in one: \(reply).") : Text("This allows a forced mate in \(n) moves, starting with \(reply).")
    case .missedMate(let n):
      return n == 1 ? Text("Mate in one was possible with \(best).") : Text("A forced mate in \(n) moves was possible, starting with \(best).")
    case .losesPiece(let kind):
      switch kind {
      case .knight: return Text("This allows \(reply), winning a knight.")
      case .bishop: return Text("This allows \(reply), winning a bishop.")
      case .rook: return Text("This allows \(reply), winning a rook.")
      case .queen: return Text("This allows \(reply), winning the queen.")
      default: return nil
      }
    case .missedCapture(let kind):
      switch kind {
      case .knight: return Text("\(best) would have won a knight.")
      case .bishop: return Text("\(best) would have won a bishop.")
      case .rook: return Text("\(best) would have won a rook.")
      case .queen: return Text("\(best) would have won the queen.")
      default: return nil
      }
    }
  }
}

/// Accuracy and move-class counts of one side.
struct SideSummary: View {
  let name: String
  let side: Side
  let report: GameReport

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(verbatim: name)
        .font(.caption.weight(.semibold))
        .lineLimit(1)
      if let accuracy = report.accuracy(of: side) {
        Text(verbatim: String(format: "%.1f %%", accuracy))
          .font(.title2.weight(.bold).monospacedDigit())
      }
      if let rating = report.estimatedRating(of: side) {
        Text("Performance ≈ \(rating)")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      HStack(spacing: 8) {
        ForEach([MoveClass.inaccuracy, .mistake, .blunder], id: \.self) { classification in
          HStack(spacing: 3) {
            ClassificationBadge(classification: classification, size: 14)
            Text(verbatim: "\(report.count(classification, for: side))")
              .font(.caption.monospacedDigit())
          }
        }
        let misses = report.count(.miss, for: side)
        if misses > 0 {
          HStack(spacing: 3) {
            ClassificationBadge(classification: .miss, size: 14)
            Text(verbatim: "\(misses)").font(.caption.monospacedDigit())
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Full statistics of a reviewed game.
struct ReportSheet: View {
  let game: StoredGame
  let report: GameReport
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section {
          Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
              Text(verbatim: "")
              Text(verbatim: game.white).font(.caption.weight(.semibold)).lineLimit(1)
              Text(verbatim: game.black).font(.caption.weight(.semibold)).lineLimit(1)
            }
            GridRow {
              Text("Accuracy")
              Text(verbatim: report.accuracyWhite.map { String(format: "%.1f %%", $0) } ?? "–")
              Text(verbatim: report.accuracyBlack.map { String(format: "%.1f %%", $0) } ?? "–")
            }
            GridRow {
              Text("Performance")
              Text(verbatim: report.estimatedRatingWhite.map { "≈ \($0)" } ?? "–")
              Text(verbatim: report.estimatedRatingBlack.map { "≈ \($0)" } ?? "–")
            }
            Divider().gridCellColumns(3)
            ForEach(MoveClass.reportOrder, id: \.self) { classification in
              GridRow {
                HStack(spacing: 6) {
                  ClassificationBadge(classification: classification, size: 16)
                  Text(classification.title)
                }
                Text(verbatim: "\(report.count(classification, for: .white))").monospacedDigit()
                Text(verbatim: "\(report.count(classification, for: .black))").monospacedDigit()
              }
            }
          }
          .font(.subheadline)
        } footer: {
          Text("Performance is a rough estimate from the average centipawn loss of this one game.")
        }

        Section("Game") {
          if let opening = game.opening {
            LabeledContent("Opening", value: "\(opening.eco) \(opening.name)")
          }
          if let termination = game.termination {
            LabeledContent("Ended by") { Text(termination.title) }
          }
          LabeledContent("Time control") { Text(game.timeClass.title) }
          LabeledContent("Date") { Text(game.date, format: .dateTime.day().month().year().hour().minute()) }
          if let depth = game.analysisDepth {
            LabeledContent("Analysis depth", value: "\(depth)")
          }
          if let link = game.url.flatMap(URL.init(string:)) {
            Link(destination: link) {
              Label("Open on chess.com", systemImage: "safari")
            }
          }
        }
      }
      .navigationTitle("Report")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}
