import ChessCore
import Foundation
import XCTest

@testable import StockfishKit

/// Needs the NNUE file: set STOCKFISH_NNUE to its path (CI does this).
final class StockfishEngineTests: XCTestCase {
  private func startedEngine() async throws -> StockfishEngine {
    guard let path = ProcessInfo.processInfo.environment["STOCKFISH_NNUE"] else {
      throw XCTSkip("Set STOCKFISH_NNUE to the network file to run engine tests")
    }
    let engine = StockfishEngine.shared
    try await engine.start(
      networkFile: URL(fileURLWithPath: path),
      configuration: EngineConfiguration(threads: 2, hashMB: 32))
    return engine
  }

  private func finalSnapshot(_ stream: AsyncStream<AnalysisSnapshot>) async -> AnalysisSnapshot? {
    var last: AnalysisSnapshot?
    for await snapshot in stream { last = snapshot }
    return last
  }

  func testFindsMateInOne() async throws {
    let engine = try await startedEngine()
    // 1.e4 e5 2.Bc4 Nc6 3.Qf3 d6?? – White mates with Qxf7#.
    let fen = "r1bqkbnr/ppp2ppp/2np4/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 0 4"
    let result = await finalSnapshot(await engine.analyze(fen: fen, limit: .depth(12), multiPV: 2))

    XCTAssertEqual(result?.bestMove, "f3f7")
    XCTAssertEqual(result?.lines.first?.score, .mate(1))
    XCTAssertEqual(result?.lines.count, 2)
    let san = ChessPosition(fen: fen)!.sanLine(uciMoves: result?.lines.first?.pv ?? [])
    XCTAssertEqual(san.first, "Qxf7#")
  }

  func testNewRequestReplacesRunningSearch() async throws {
    let engine = try await startedEngine()
    let first = await engine.analyze(fen: ChessPosition.startFEN, limit: .time(milliseconds: 20_000))
    let second = await engine.analyze(fen: ChessPosition.startFEN, limit: .depth(8))

    let firstResult = await finalSnapshot(first)
    XCTAssertNotNil(firstResult?.bestMove, "the replaced search still finishes with a bestmove")
    XCTAssertEqual(firstResult?.wasStopped, true)

    let secondResult = await finalSnapshot(second)
    XCTAssertNotNil(secondResult?.bestMove)
    XCTAssertGreaterThanOrEqual(secondResult?.depth ?? 0, 8)
    XCTAssertEqual(secondResult?.wasStopped, false)
  }

  func testEvaluateReturnsTheFinishedSearch() async throws {
    let engine = try await startedEngine()
    let fen = "r1bqkbnr/ppp2ppp/2np4/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 0 4"
    let result = await engine.evaluate(fen: fen, limit: .depth(10), multiPV: 2)
    XCTAssertEqual(result?.lines.first?.pv.first, "f3f7")
    XCTAssertEqual(result?.lines.count, 2)
  }

  func testEvaluationOfStartPositionIsBalanced() async throws {
    let engine = try await startedEngine()
    let result = await finalSnapshot(await engine.analyze(fen: ChessPosition.startFEN, limit: .depth(14)))
    guard case .centipawns(let cp)? = result?.lines.first?.score else {
      return XCTFail("expected a centipawn score")
    }
    XCTAssertLessThan(abs(cp), 80)
  }
}
