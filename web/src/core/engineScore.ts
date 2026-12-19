import type { Side } from './types';

/** An engine evaluation from the side to move's point of view: centipawns or moves to mate
 * (positive = the side to move mates; mate 0 only for positions that are already mate). */
export interface EngineScore {
  kind: 'cp' | 'mate';
  value: number;
}

export const cp = (value: number): EngineScore => ({ kind: 'cp', value });
export const mate = (value: number): EngineScore => ({ kind: 'mate', value });

export const negated = (s: EngineScore): EngineScore => ({ kind: s.kind, value: -s.value });

export const whitePerspective = (s: EngineScore, sideToMove: Side) =>
  sideToMove === 'white' ? s : negated(s);

/** lichess formula: https://lichess.org/page/accuracy */
export function winProbabilityFromCentipawns(centipawns: number): number {
  const clamped = Math.max(-1000, Math.min(1000, centipawns));
  return (50 + 50 * (2 / (1 + Math.exp(-0.00368208 * clamped)) - 1)) / 100;
}

/** Centipawns limited to ±1000; mates count as ±1000. */
export function cappedCentipawns(s: EngineScore): number {
  if (s.kind === 'mate') return s.value > 0 ? 1000 : -1000;
  return Math.max(-1000, Math.min(1000, s.value));
}

/** Expected score (0…1) for the side this score belongs to, mates counted as ±10 pawns. */
export const expectedScore = (s: EngineScore) => winProbabilityFromCentipawns(cappedCentipawns(s));

/** "+0.34", "-1.20", "M3" or "-M2". Call on a White-perspective score. */
export function displayScore(s: EngineScore): string {
  if (s.kind === 'mate') return s.value >= 0 ? `M${s.value}` : `-M${-s.value}`;
  if (s.value === 0) return '0.00';
  return (s.value > 0 ? '+' : '') + (s.value / 100).toFixed(2);
}

/** One parsed "info …" line of a UCI engine. */
export interface UCIInfo {
  depth?: number;
  multiPV: number;
  score?: EngineScore;
  bound?: 'lower' | 'upper';
  nodes?: number;
  nps?: number;
  pv: string[];
}

/** Null for lines that are not search info (including "info string"). */
export function parseInfo(line: string): UCIInfo | null {
  const t = line.trim().split(/\s+/);
  if (t[0] !== 'info') return null;
  const info: UCIInfo = { multiPV: 1, pv: [] };
  const int = (i: number) => (i < t.length && /^-?\d+$/.test(t[i]) ? Number(t[i]) : undefined);
  let i = 1;
  while (i < t.length) {
    switch (t[i]) {
      case 'string':
        return null;
      case 'depth':
        info.depth = int(i + 1);
        i += 2;
        break;
      case 'multipv':
        info.multiPV = int(i + 1) ?? 1;
        i += 2;
        break;
      case 'nodes':
        info.nodes = int(i + 1);
        i += 2;
        break;
      case 'nps':
        info.nps = int(i + 1);
        i += 2;
        break;
      case 'score': {
        const value = int(i + 2);
        if (value === undefined) return null;
        info.score = t[i + 1] === 'mate' ? mate(value) : cp(value);
        i += 3;
        if (t[i] === 'lowerbound') {
          info.bound = 'lower';
          i++;
        } else if (t[i] === 'upperbound') {
          info.bound = 'upper';
          i++;
        }
        break;
      }
      case 'wdl':
        i += 4;
        break;
      case 'pv':
        info.pv = t.slice(i + 1);
        i = t.length;
        break;
      case 'seldepth':
      case 'time':
      case 'currmove':
      case 'currmovenumber':
      case 'hashfull':
      case 'tbhits':
      case 'cpuload':
        i += 2;
        break;
      default:
        i++;
    }
  }
  return info;
}
