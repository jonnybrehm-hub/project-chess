import ChessCore
import StockfishKit
import SwiftUI

/// Vertical evaluation bar. White's share grows from White's side of the board.
struct EvalBar: View {
  /// From White's point of view; nil shows an even bar without text.
  let score: EngineScore?
  let orientation: Side

  var body: some View {
    GeometryReader { geometry in
      let white = score?.winProbability ?? 0.5
      let whiteAtBottom = orientation == .white
      ZStack(alignment: whiteAtBottom ? .bottom : .top) {
        Rectangle().fill(Color(white: 0.22))
        Rectangle()
          .fill(Color(white: 0.96))
          .frame(height: geometry.size.height * white)
      }
      .overlay(alignment: labelAlignment(white: white, whiteAtBottom: whiteAtBottom)) {
        if let score {
          Text(verbatim: score.barText)
            .font(.system(size: 8, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .foregroundStyle(white >= 0.5 ? Color(white: 0.2) : Color(white: 0.9))
            .padding(.vertical, 3)
        }
      }
      .animation(.easeInOut(duration: 0.35), value: white)
    }
    .clipShape(RoundedRectangle(cornerRadius: 3))
  }

  /// The number sits at the end of the side that is better.
  private func labelAlignment(white: Double, whiteAtBottom: Bool) -> Alignment {
    (white >= 0.5) == whiteAtBottom ? .bottom : .top
  }
}

extension EngineScore {
  /// Compact text for the eval bar: `0.3`, `2.1`, `M4`.
  var barText: String {
    switch self {
    case .centipawns(let cp): String(format: "%.1f", Double(abs(cp)) / 100)
    case .mate(let n): "M\(abs(n))"
    }
  }
}

/// The engine's top lines in SAN; tapping a line plays its first move.
struct EngineLinesView: View {
  let model: AnalysisModel
  let notation: NotationStyle

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      header
      if model.engineEnabled {
        let lines = model.currentSnapshot?.lines ?? []
        if lines.isEmpty {
          placeholder
        } else {
          ForEach(lines) { line in
            lineRow(line)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(minHeight: 96, alignment: .top)
  }

  private var header: some View {
    HStack {
      Toggle(isOn: Binding(get: { model.engineEnabled }, set: { model.setEngineEnabled($0) })) {
        Text(verbatim: "Stockfish 19")
          .font(.subheadline.weight(.semibold))
      }
      .toggleStyle(.switch)
      .fixedSize()
      Spacer()
      if model.engineEnabled, let snapshot = model.currentSnapshot {
        Text("Depth \(snapshot.depth)")
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
        if let nps = snapshot.nodesPerSecond {
          Text(verbatim: "· \(nps / 1000) kN/s")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  @ViewBuilder
  private var placeholder: some View {
    switch model.engineState {
    case .unavailable:
      Label("Engine unavailable", systemImage: "exclamationmark.triangle")
        .font(.footnote)
        .foregroundStyle(.orange)
    case .starting:
      Label("Engine starting…", systemImage: "hourglass")
        .font(.footnote)
        .foregroundStyle(.secondary)
    default:
      if model.position.legalMoves.isEmpty {
        EmptyView()
      } else {
        ProgressView().controlSize(.small)
      }
    }
  }

  private func lineRow(_ line: EngineLine) -> some View {
    let position = model.position
    let score = line.score.whitePerspective(sideToMove: position.sideToMove)
    let san = position.sanLine(uciMoves: line.pv, limit: 10)
    let text = numbered(san, from: position).joined(separator: " ")
    return Button {
      if let first = line.pv.first { model.playEngineMove(first) }
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(verbatim: score.displayText)
          .font(.footnote.monospacedDigit().weight(.semibold))
          .frame(width: 52, alignment: .leading)
          .padding(.vertical, 2)
          .background(
            RoundedRectangle(cornerRadius: 4)
              .fill(score.winProbability >= 0.5 ? Color(white: 0.95) : Color(white: 0.2)))
          .foregroundStyle(score.winProbability >= 0.5 ? Color.black : Color.white)
          .multilineTextAlignment(.center)
        Text(verbatim: text)
          .font(.footnote)
          .lineLimit(1)
          .truncationMode(.tail)
          .foregroundStyle(.primary)
      }
    }
    .buttonStyle(.plain)
  }

  /// Adds move numbers: `12. Nf3 Nc6 13. Bb5` or `12… Nc6 13. Bb5`.
  private func numbered(_ san: [String], from position: ChessPosition) -> [String] {
    var number = position.fullmoveNumber
    var whiteToMove = position.sideToMove == .white
    var result: [String] = []
    for (index, move) in san.enumerated() {
      let shown = SANFormatter.format(move, style: notation)
      if whiteToMove {
        result.append("\(number). \(shown)")
      } else {
        result.append(index == 0 ? "\(number)… \(shown)" : shown)
        number += 1
      }
      whiteToMove.toggle()
    }
    return result
  }
}

/// Horizontally scrolling move list; tap a move to jump there.
struct MoveListView: View {
  let line: GameLine
  let notation: NotationStyle
  /// Review classes per move; notable ones are colored.
  var classifications: [MoveClass] = []
  let onSelect: (Int) -> Void

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 4) {
          if line.moves.isEmpty {
            Text("No moves yet")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
          ForEach(Array(line.moves.enumerated()), id: \.offset) { index, move in
            if let number = moveNumber(at: index) {
              Text(verbatim: number)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            let notable = classifications.indices.contains(index) && classifications[index].isNotable
            HStack(spacing: 2) {
              Text(verbatim: SANFormatter.format(move.san, style: notation))
                .font(.footnote.weight(index + 1 == line.currentIndex || notable ? .bold : .regular))
                .foregroundStyle(notable ? classifications[index].color : .primary)
              if notable {
                ClassificationBadge(classification: classifications[index], size: 12)
              }
            }
              .padding(.horizontal, 5)
              .padding(.vertical, 3)
              .background(
                RoundedRectangle(cornerRadius: 4)
                  .fill(index + 1 == line.currentIndex ? Color.accentColor.opacity(0.25) : .clear))
              .id(index)
              .onTapGesture { onSelect(index + 1) }
          }
        }
        .padding(.horizontal)
      }
      .frame(height: 28)
      .onChange(of: line.currentIndex) { _, newValue in
        withAnimation { proxy.scrollTo(max(0, newValue - 1), anchor: .center) }
      }
    }
  }

  private func moveNumber(at index: Int) -> String? {
    let start = line.startPosition
    let whiteStarts = start.sideToMove == .white
    let ply = index + (whiteStarts ? 0 : 1)
    let number = start.fullmoveNumber + ply / 2
    if ply % 2 == 0 { return "\(number)." }
    return index == 0 ? "\(number)…" : nil
  }
}
