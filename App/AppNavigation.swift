import ChessCore
import Observation

/// App-wide navigation: the selected tab and the shared analysis board,
/// so other screens can open a position there.
@Observable
final class AppNavigation {
  enum Tab: Hashable { case home, games, openings, bots, analysis }

  var selection: Tab = .games
  let analysis = AnalysisModel()

  /// Shows a game on the analysis board at the given move.
  func openInAnalysis(start: ChessPosition, moves: [ChessMove], index: Int, orientation: Side) {
    analysis.load(start: start, moves: moves, index: index, orientation: orientation)
    selection = .analysis
  }
}
