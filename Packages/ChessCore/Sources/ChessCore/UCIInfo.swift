/// One parsed `info ...` line from a UCI engine.
public struct UCIInfo: Hashable, Sendable {
  public enum Bound: Hashable, Sendable { case lower, upper }

  public var depth: Int?
  public var selectiveDepth: Int?
  public var multiPV = 1
  public var score: EngineScore?
  public var bound: Bound?
  public var nodes: Int?
  public var nodesPerSecond: Int?
  public var timeMs: Int?
  /// Principal variation in UCI notation.
  public var pv: [String] = []

  public init() {}

  /// Returns nil for lines that are not search info (including `info string`).
  public static func parse(_ line: String) -> UCIInfo? {
    let t = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    guard t.first == "info" else { return nil }
    var info = UCIInfo()
    var i = 1

    func int(at index: Int) -> Int? { index < t.count ? Int(t[index]) : nil }

    while i < t.count {
      switch t[i] {
      case "string":
        return nil
      case "depth":
        info.depth = int(at: i + 1); i += 2
      case "seldepth":
        info.selectiveDepth = int(at: i + 1); i += 2
      case "multipv":
        info.multiPV = int(at: i + 1) ?? 1; i += 2
      case "nodes":
        info.nodes = int(at: i + 1); i += 2
      case "nps":
        info.nodesPerSecond = int(at: i + 1); i += 2
      case "time":
        info.timeMs = int(at: i + 1); i += 2
      case "score":
        guard i + 2 < t.count, let value = Int(t[i + 2]) else { return nil }
        info.score = t[i + 1] == "mate" ? .mate(value) : .centipawns(value)
        i += 3
        if i < t.count, t[i] == "lowerbound" { info.bound = .lower; i += 1 }
        else if i < t.count, t[i] == "upperbound" { info.bound = .upper; i += 1 }
      case "wdl":
        i += 4
      case "pv":
        info.pv = Array(t[(i + 1)...])
        i = t.count
      case "currmove", "currmovenumber", "hashfull", "tbhits", "cpuload", "refutation":
        i += 2
      default:
        i += 1
      }
    }
    return info
  }
}
