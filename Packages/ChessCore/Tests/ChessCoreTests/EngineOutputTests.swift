import XCTest

@testable import ChessCore

final class EngineOutputTests: XCTestCase {
  func testParsesStockfishInfoLine() {
    let line = "info depth 22 seldepth 31 multipv 2 score cp -35 upperbound nodes 2412345 nps 1203000 hashfull 412 tbhits 0 time 2005 pv e7e5 g1f3 b8c6"
    let info = UCIInfo.parse(line)
    XCTAssertEqual(info?.depth, 22)
    XCTAssertEqual(info?.selectiveDepth, 31)
    XCTAssertEqual(info?.multiPV, 2)
    XCTAssertEqual(info?.score, .centipawns(-35))
    XCTAssertEqual(info?.bound, .upper)
    XCTAssertEqual(info?.nodes, 2_412_345)
    XCTAssertEqual(info?.timeMs, 2005)
    XCTAssertEqual(info?.pv, ["e7e5", "g1f3", "b8c6"])
  }

  func testParsesMateScoreWithWDL() {
    let info = UCIInfo.parse("info depth 12 multipv 1 score mate -3 wdl 0 0 1000 nodes 100 pv h7h8")
    XCTAssertEqual(info?.score, .mate(-3))
    XCTAssertEqual(info?.nodes, 100)
    XCTAssertEqual(info?.pv, ["h7h8"])
  }

  func testIgnoresInfoStringAndOtherLines() {
    XCTAssertNil(UCIInfo.parse("info string NNUE evaluation using nn-1a298aa575a0.nnue"))
    XCTAssertNil(UCIInfo.parse("bestmove e2e4 ponder e7e5"))
  }

  func testWinProbability() {
    XCTAssertEqual(WinProbability.fromCentipawns(0), 0.5, accuracy: 1e-9)
    XCTAssertEqual(WinProbability.fromCentipawns(300), 0.7511, accuracy: 0.001)
    XCTAssertEqual(WinProbability.fromCentipawns(-300), 1 - WinProbability.fromCentipawns(300), accuracy: 1e-9)
    XCTAssertEqual(WinProbability.fromCentipawns(5000), WinProbability.fromCentipawns(1000), "clamped")
    XCTAssertEqual(EngineScore.mate(2).winProbability, 1)
    XCTAssertEqual(EngineScore.mate(-2).winProbability, 0)
  }

  func testPerspectiveAndDisplay() {
    XCTAssertEqual(EngineScore.centipawns(34).whitePerspective(sideToMove: .black), .centipawns(-34))
    XCTAssertEqual(EngineScore.mate(3).whitePerspective(sideToMove: .black), .mate(-3))
    XCTAssertEqual(EngineScore.centipawns(34).displayText, "+0.34")
    XCTAssertEqual(EngineScore.centipawns(-120).displayText, "-1.20")
    XCTAssertEqual(EngineScore.centipawns(0).displayText, "0.00")
    XCTAssertEqual(EngineScore.mate(3).displayText, "M3")
    XCTAssertEqual(EngineScore.mate(-2).displayText, "-M2")
  }
}
