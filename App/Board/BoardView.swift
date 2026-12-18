import ChessCore
import SwiftUI

/// An arrow drawn on the board, e.g. the engine's best move.
struct BoardArrow: Hashable {
  let from: Square
  let to: Square
  let color: Color
}

/// A move-classification badge shown at the corner of a square.
struct SquareBadge: Hashable {
  let square: Square
  let classification: MoveClass
}

/// Interactive chess board: drag-and-drop and tap-to-move, promotion picker,
/// last-move/check highlights, legal-move hints, arrows and animated pieces.
struct BoardView: View {
  let position: ChessPosition
  var orientation: Side = .white
  var lastMove: ChessMove?
  var arrows: [BoardArrow] = []
  var badge: SquareBadge?
  /// Sides the user may move. Empty means view only.
  var movableSides: Set<Side> = [.white, .black]
  var onMove: (ChessMove) -> Void = { _ in }

  @AppStorage(AppSettings.Key.boardColors) private var boardColorsRaw = BoardColors.green.rawValue
  @AppStorage(AppSettings.Key.showCoordinates) private var showCoordinates = true

  @State private var placed: [PlacedPiece] = []
  @State private var nextPieceID = 0
  @State private var selected: Square?
  @State private var drag: DragState?
  @State private var gestureOrigin: Square?
  @State private var promotion: PromotionRequest?
  @State private var skipNextAnimation = false

  private var colors: BoardColors { BoardColors(rawValue: boardColorsRaw) ?? .green }

  var body: some View {
    GeometryReader { geometry in
      let side = min(geometry.size.width, geometry.size.height)
      let sq = side / 8
      ZStack(alignment: .topLeading) {
        squares(sq)
        highlights(sq)
        if showCoordinates { coordinates(sq) }
        moveHints(sq)
        pieces(sq)
        ArrowLayer(arrows: arrows, squareSize: sq, point: { point(for: $0, sq) })
        if let badge {
          let center = point(for: badge.square, sq)
          ClassificationBadge(classification: badge.classification, size: sq * 0.42)
            .position(x: min(center.x + sq * 0.36, side - sq * 0.21), y: max(center.y - sq * 0.36, sq * 0.21))
            .allowsHitTesting(false)
        }
        if let drag {
          Image(drag.piece.assetName)
            .resizable()
            .frame(width: sq * 1.25, height: sq * 1.25)
            .position(x: drag.location.x, y: drag.location.y - sq * 0.35)
            .allowsHitTesting(false)
        }
        if let promotion {
          promotionPicker(promotion, sq)
        }
      }
      .frame(width: side, height: side)
      .contentShape(Rectangle())
      .gesture(boardGesture(sq))
    }
    .aspectRatio(1, contentMode: .fit)
    .onAppear { syncPieces(animated: false) }
    .onChange(of: position.fen) {
      selected = nil
      promotion = nil
      syncPieces(animated: !skipNextAnimation)
      skipNextAnimation = false
    }
  }

  // MARK: - Layers

  private func squares(_ sq: CGFloat) -> some View {
    Canvas { context, _ in
      for square in Square.all {
        context.fill(
          Path(rect(for: square, sq)),
          with: .color(square.isLight ? colors.light : colors.dark))
      }
    }
  }

  private func highlights(_ sq: CGFloat) -> some View {
    Canvas { context, _ in
      let highlight = Color(hex: 0xF6F669).opacity(0.5)
      if let lastMove {
        context.fill(Path(rect(for: lastMove.from, sq)), with: .color(highlight))
        context.fill(Path(rect(for: lastMove.to, sq)), with: .color(highlight))
      }
      if let selected {
        context.fill(Path(rect(for: selected, sq)), with: .color(Color(hex: 0xF6F669).opacity(0.7)))
      }
      if position.isInCheck, let king = position.kingSquare(of: position.sideToMove) {
        let r = rect(for: king, sq)
        context.fill(
          Path(ellipseIn: r),
          with: .radialGradient(
            Gradient(colors: [.red, .red.opacity(0.6), .clear]),
            center: CGPoint(x: r.midX, y: r.midY), startRadius: 0, endRadius: sq * 0.6))
      }
    }
    .allowsHitTesting(false)
  }

  private func coordinates(_ sq: CGFloat) -> some View {
    let font = Font.system(size: sq * 0.2, weight: .semibold)
    return ZStack(alignment: .topLeading) {
      ForEach(0..<8, id: \.self) { col in
        let square = squareAt(col: col, row: 7)
        Text(square.fileLetter)
          .font(font)
          .foregroundStyle(square.isLight ? colors.dark : colors.light)
          .position(x: (CGFloat(col) + 0.88) * sq, y: 7.82 * sq)
      }
      ForEach(0..<8, id: \.self) { row in
        let square = squareAt(col: 0, row: row)
        Text(verbatim: "\(square.rank + 1)")
          .font(font)
          .foregroundStyle(square.isLight ? colors.dark : colors.light)
          .position(x: 0.12 * sq, y: (CGFloat(row) + 0.16) * sq)
      }
    }
    .allowsHitTesting(false)
  }

  private func moveHints(_ sq: CGFloat) -> some View {
    let origin = drag?.from ?? selected
    let targets = origin.map { position.legalDestinations(from: $0) } ?? []
    return Canvas { context, _ in
      for target in targets {
        let r = rect(for: target, sq)
        if position.piece(at: target) != nil {
          let ring = Path(ellipseIn: r.insetBy(dx: sq * 0.04, dy: sq * 0.04))
          context.stroke(ring, with: .color(.black.opacity(0.22)), lineWidth: sq * 0.08)
        } else {
          let dot = Path(ellipseIn: r.insetBy(dx: sq * 0.35, dy: sq * 0.35))
          context.fill(dot, with: .color(.black.opacity(0.22)))
        }
      }
    }
    .allowsHitTesting(false)
  }

  private func pieces(_ sq: CGFloat) -> some View {
    ForEach(placed) { item in
      Image(item.piece.assetName)
        .resizable()
        .interpolation(.high)
        .frame(width: sq, height: sq)
        .position(point(for: item.square, sq))
        .opacity(drag?.pieceID == item.id ? 0 : 1)
    }
    .allowsHitTesting(false)
  }

  private func promotionPicker(_ request: PromotionRequest, _ sq: CGFloat) -> some View {
    let side = position.sideToMove
    let target = point(for: request.to, sq)
    let downward = target.y < sq * 4
    return ZStack(alignment: .topLeading) {
      Color.black.opacity(0.35)
        .onTapGesture { promotion = nil }
      ForEach(Array(PieceKind.promotionChoices.enumerated()), id: \.offset) { index, kind in
        let offset = CGFloat(index) * sq * (downward ? 1 : -1)
        Button {
          promotion = nil
          onMove(ChessMove(from: request.from, to: request.to, promotion: kind))
        } label: {
          Image(ColoredPiece(kind, side).assetName)
            .resizable()
            .padding(sq * 0.06)
            .frame(width: sq, height: sq)
            .background(Circle().fill(Color(white: 0.95)))
        }
        .buttonStyle(.plain)
        .position(x: target.x, y: target.y + offset)
      }
    }
  }

  // MARK: - Interaction

  private func boardGesture(_ sq: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        guard promotion == nil else { return }
        if gestureOrigin == nil {
          gestureOrigin = square(at: value.startLocation, sq)
        }
        let distance = hypot(value.translation.width, value.translation.height)
        if drag == nil, distance > sq * 0.15, let origin = gestureOrigin, canMovePiece(at: origin),
          let item = placed.first(where: { $0.square == origin })
        {
          drag = DragState(pieceID: item.id, piece: item.piece, from: origin, location: value.location)
          selected = origin
        }
        drag?.location = value.location
      }
      .onEnded { value in
        defer {
          gestureOrigin = nil
          drag = nil
        }
        guard promotion == nil else { return }
        if let drag {
          if let target = square(at: value.location, sq), target != drag.from {
            attemptMove(from: drag.from, to: target, viaDrag: true)
          }
        } else if let tapped = square(at: value.location, sq) {
          handleTap(on: tapped)
        }
      }
  }

  private func handleTap(on square: Square) {
    if let selected {
      if selected == square {
        self.selected = nil
        return
      }
      if position.legalDestinations(from: selected).contains(square) {
        attemptMove(from: selected, to: square, viaDrag: false)
        return
      }
    }
    selected = canMovePiece(at: square) ? square : nil
  }

  private func attemptMove(from: Square, to: Square, viaDrag: Bool) {
    guard position.legalDestinations(from: from).contains(to) else {
      selected = canMovePiece(at: to) ? to : nil
      return
    }
    if position.isPromotion(from: from, to: to) {
      promotion = PromotionRequest(from: from, to: to)
      return
    }
    skipNextAnimation = viaDrag
    selected = nil
    onMove(ChessMove(from: from, to: to))
  }

  private func canMovePiece(at square: Square) -> Bool {
    guard let piece = position.piece(at: square) else { return false }
    return piece.side == position.sideToMove && movableSides.contains(piece.side)
  }

  // MARK: - Geometry

  private func squareAt(col: Int, row: Int) -> Square {
    let file = orientation == .white ? col : 7 - col
    let rank = orientation == .white ? 7 - row : row
    return Square(file: file, rank: rank)!
  }

  private func point(for square: Square, _ sq: CGFloat) -> CGPoint {
    let col = orientation == .white ? square.file : 7 - square.file
    let row = orientation == .white ? 7 - square.rank : square.rank
    return CGPoint(x: (CGFloat(col) + 0.5) * sq, y: (CGFloat(row) + 0.5) * sq)
  }

  private func rect(for square: Square, _ sq: CGFloat) -> CGRect {
    let center = point(for: square, sq)
    return CGRect(x: center.x - sq / 2, y: center.y - sq / 2, width: sq, height: sq)
  }

  private func square(at point: CGPoint, _ sq: CGFloat) -> Square? {
    let col = Int((point.x / sq).rounded(.down))
    let row = Int((point.y / sq).rounded(.down))
    guard (0..<8).contains(col), (0..<8).contains(row) else { return nil }
    return squareAt(col: col, row: row)
  }

  private func syncPieces(animated: Bool) {
    let updated = PiecePlacement.reconcile(old: placed, with: position.pieces, nextID: &nextPieceID)
    if animated {
      withAnimation(.easeOut(duration: 0.2)) { placed = updated }
    } else {
      placed = updated
    }
  }
}

private struct DragState {
  let pieceID: Int
  let piece: ColoredPiece
  let from: Square
  var location: CGPoint
}

private struct PromotionRequest: Equatable {
  let from: Square
  let to: Square
}

/// A piece with a stable identity, so SwiftUI can animate it from square to square.
struct PlacedPiece: Identifiable, Equatable {
  let id: Int
  let piece: ColoredPiece
  var square: Square
}

enum PiecePlacement {
  /// Keeps identities of pieces that stayed or moved, so moves animate and
  /// browsing through a game slides pieces instead of redrawing the board.
  static func reconcile(old: [PlacedPiece], with pieces: [Square: ColoredPiece], nextID: inout Int) -> [PlacedPiece] {
    var unused = old
    var result: [PlacedPiece] = []
    var unmatched: [(Square, ColoredPiece)] = []

    for (square, piece) in pieces {
      if let index = unused.firstIndex(where: { $0.square == square && $0.piece == piece }) {
        result.append(unused.remove(at: index))
      } else {
        unmatched.append((square, piece))
      }
    }
    for (square, piece) in unmatched.sorted(by: { $0.0 < $1.0 }) {
      let candidates = unused.indices.filter { unused[$0].piece == piece }
      if let best = candidates.min(by: { distance(unused[$0].square, square) < distance(unused[$1].square, square) }) {
        var moved = unused.remove(at: best)
        moved.square = square
        result.append(moved)
      } else {
        result.append(PlacedPiece(id: nextID, piece: piece, square: square))
        nextID += 1
      }
    }
    return result
  }

  private static func distance(_ a: Square, _ b: Square) -> Int {
    max(abs(a.file - b.file), abs(a.rank - b.rank))
  }
}

/// Draws arrows between square centres.
struct ArrowLayer: View {
  let arrows: [BoardArrow]
  let squareSize: CGFloat
  let point: (Square) -> CGPoint

  var body: some View {
    Canvas { context, _ in
      for arrow in arrows {
        let from = point(arrow.from)
        let to = point(arrow.to)
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 0 else { continue }
        let ux = dx / length, uy = dy / length
        let px = -uy, py = ux
        let shaft = squareSize * 0.16
        let headLength = squareSize * 0.42
        let headWidth = squareSize * 0.44
        let start = CGPoint(x: from.x + ux * squareSize * 0.2, y: from.y + uy * squareSize * 0.2)
        let neck = CGPoint(x: to.x - ux * headLength, y: to.y - uy * headLength)

        var path = Path()
        path.move(to: CGPoint(x: start.x + px * shaft / 2, y: start.y + py * shaft / 2))
        path.addLine(to: CGPoint(x: neck.x + px * shaft / 2, y: neck.y + py * shaft / 2))
        path.addLine(to: CGPoint(x: neck.x + px * headWidth / 2, y: neck.y + py * headWidth / 2))
        path.addLine(to: to)
        path.addLine(to: CGPoint(x: neck.x - px * headWidth / 2, y: neck.y - py * headWidth / 2))
        path.addLine(to: CGPoint(x: neck.x - px * shaft / 2, y: neck.y - py * shaft / 2))
        path.addLine(to: CGPoint(x: start.x - px * shaft / 2, y: start.y - py * shaft / 2))
        path.closeSubpath()
        context.fill(path, with: .color(arrow.color.opacity(0.8)))
      }
    }
    .allowsHitTesting(false)
  }
}
