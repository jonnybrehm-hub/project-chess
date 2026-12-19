// Game review: classification, accuracy and puzzles. Port of ChessCore/GameReview.swift and
// AttackMap.swift; thresholds are expected-score losses.
import {
  cappedCentipawns,
  cp,
  expectedScore,
  mate,
  whitePerspective,
  type EngineScore,
} from './engineScore';
import { Position } from './position';
import { offset, opposite, pieceValue, type Piece, type PieceKind, type PlayedMove, type Side } from './types';

/** Stockfish's verdict on one position (MultiPV 2). */
export interface PositionEvaluation {
  /** Best line's score from the side to move. */
  score: EngineScore;
  /** Principal variation in UCI; empty if the game is over. */
  pv: string[];
  secondScore?: EngineScore;
  secondMove?: string;
  depth: number;
}

export function terminalEvaluation(position: Position): PositionEvaluation | null {
  const status = position.status;
  if (status.type === 'checkmate') return { score: mate(0), pv: [], depth: 0 };
  if (status.type === 'stalemate') return { score: cp(0), pv: [], depth: 0 };
  return null;
}

export type MoveClass =
  | 'brilliant'
  | 'great'
  | 'best'
  | 'excellent'
  | 'good'
  | 'book'
  | 'forced'
  | 'inaccuracy'
  | 'mistake'
  | 'miss'
  | 'blunder';

export const reportOrder: MoveClass[] = [
  'brilliant', 'great', 'best', 'excellent', 'good', 'book', 'forced', 'inaccuracy', 'mistake', 'miss', 'blunder',
];

export const isMistakeClass = (c: MoveClass) => c === 'mistake' || c === 'blunder' || c === 'miss';
export const isNotableClass = (c: MoveClass) =>
  c === 'brilliant' || c === 'great' || c === 'inaccuracy' || c === 'mistake' || c === 'miss' || c === 'blunder';

export type MoveInsight =
  | { type: 'none' }
  | { type: 'allowsMate'; moves: number }
  | { type: 'missedMate'; moves: number }
  | { type: 'losesPiece'; kind: PieceKind }
  | { type: 'missedCapture'; kind: PieceKind }
  | { type: 'sacrifice'; kind: PieceKind };

const none: MoveInsight = { type: 'none' };

export interface MoveReview {
  ply: number;
  side: Side;
  played: PlayedMove;
  classification: MoveClass;
  insight: MoveInsight;
  expectedLoss: number;
  accuracy: number;
  winBefore: number;
  winAfter: number;
  /** White's point of view. */
  scoreBefore: EngineScore;
  scoreAfter: EngineScore;
  bestMove?: string;
  bestLine: string[];
  replyLine: string[];
}

export interface MistakePuzzle {
  id: string;
  gameID: string;
  ply: number;
  fen: string;
  side: Side;
  playedSAN: string;
  classification: MoveClass;
  goodMoves: string[];
  bestMove: string;
  winBefore: number;
}

export type PuzzleVerdict = { type: 'solved' } | { type: 'alternative' } | { type: 'wrong'; loss: number };

/** `scoreAfter` is the engine score after `uci` (opponent's view), only needed for other moves. */
export function puzzleVerdict(puzzle: MistakePuzzle, uci: string, scoreAfter?: EngineScore): PuzzleVerdict | null {
  if (puzzle.goodMoves.includes(uci)) return uci === puzzle.bestMove ? { type: 'solved' } : { type: 'alternative' };
  if (!scoreAfter) return null;
  const loss = puzzle.winBefore - (1 - expectedScore(scoreAfter));
  return loss <= 0.03 ? { type: 'alternative' } : { type: 'wrong', loss: Math.max(0, loss) };
}

export interface GameReport {
  moves: MoveReview[];
  whiteScores: EngineScore[];
  accuracyWhite?: number;
  accuracyBlack?: number;
  ratingWhite?: number;
  ratingBlack?: number;
  bookPlies: number;
}

export const reportCount = (report: GameReport, c: MoveClass, side: Side) =>
  report.moves.filter((m) => m.side === side && m.classification === c).length;

export function buildReport(
  start: Position,
  moves: string[],
  evaluations: PositionEvaluation[],
  bookPlies: number,
): GameReport | null {
  if (evaluations.length !== moves.length + 1) return null;
  const positions = [start];
  const played: PlayedMove[] = [];
  for (const uci of moves) {
    const step = positions[positions.length - 1].play(uci);
    if (!step) return null;
    played.push(step.played);
    positions.push(step.position);
  }
  const whiteScores = positions.map((p, i) => whitePerspective(evaluations[i].score, p.sideToMove));

  const reviews: MoveReview[] = [];
  for (let ply = 0; ply < moves.length; ply++) {
    const before = positions[ply];
    const after = positions[ply + 1];
    const evaluation = evaluations[ply];
    const winBefore = expectedScore(evaluation.score);
    const winAfter = 1 - expectedScore(evaluations[ply + 1].score);
    const loss = Math.max(0, winBefore - winAfter);
    let previous: Previous | undefined;
    if (ply > 0) {
      const prior = reviews[ply - 1];
      previous = {
        expectedLoss: prior.expectedLoss,
        moverWinBefore: 1 - prior.winBefore,
        move: prior.played,
        isBook: prior.classification === 'book',
      };
    }
    const [classification, insight] = classify(
      ply, bookPlies, before, after, played[ply], evaluation, evaluations[ply + 1], winBefore, winAfter, loss, previous,
    );
    reviews.push({
      ply,
      side: before.sideToMove,
      played: played[ply],
      classification,
      insight,
      expectedLoss: loss,
      accuracy: moveAccuracy(winBefore * 100, winAfter * 100),
      winBefore,
      winAfter,
      scoreBefore: whiteScores[ply],
      scoreAfter: whiteScores[ply + 1],
      bestMove: evaluation.pv[0],
      bestLine: before.sanLine(evaluation.pv, 8),
      replyLine: after.sanLine(evaluations[ply + 1].pv, 6),
    });
  }
  const accuracy = gameAccuracy(
    whiteScores.map((s) => expectedScore(s) * 100),
    start.sideToMove,
  );
  return {
    moves: reviews,
    whiteScores,
    accuracyWhite: accuracy.white,
    accuracyBlack: accuracy.black,
    ratingWhite: ratingFor('white', reviews, bookPlies),
    ratingBlack: ratingFor('black', reviews, bookPlies),
    bookPlies,
  };
}

/** Mistakes, misses and blunders of `side` (or both) as puzzles. */
export function reportPuzzles(
  report: GameReport,
  gameID: string,
  side: Side | null,
  evaluations: PositionEvaluation[],
  start: Position,
): MistakePuzzle[] {
  let position = start;
  const result: MistakePuzzle[] = [];
  for (const review of report.moves) {
    const evaluation = evaluations[review.ply];
    const best = evaluation?.pv[0];
    if (isMistakeClass(review.classification) && (side === null || review.side === side) && best) {
      const good = [best];
      if (
        evaluation.secondMove &&
        evaluation.secondScore &&
        expectedScore(evaluation.score) - expectedScore(evaluation.secondScore) <= 0.02
      ) {
        good.push(evaluation.secondMove);
      }
      result.push({
        id: `${gameID}-${review.ply}`,
        gameID,
        ply: review.ply,
        fen: position.fen,
        side: review.side,
        playedSAN: review.played.san,
        classification: review.classification,
        goodMoves: good,
        bestMove: best,
        winBefore: expectedScore(evaluation.score),
      });
    }
    position = position.playing(review.played.uci) ?? position;
  }
  return result;
}

// MARK: - Classification

interface Previous {
  expectedLoss: number;
  moverWinBefore: number;
  move: PlayedMove;
  isBook: boolean;
}

function classify(
  ply: number,
  bookPlies: number,
  before: Position,
  after: Position,
  played: PlayedMove,
  evaluation: PositionEvaluation,
  evaluationAfter: PositionEvaluation,
  winBefore: number,
  winAfter: number,
  loss: number,
  previous: Previous | undefined,
): [MoveClass, MoveInsight] {
  if (ply < bookPlies) return ['book', none];
  if (before.legalMoveCount === 1) return ['forced', none];

  const isBest = evaluation.pv[0] === played.uci;
  let c: MoveClass = 'blunder';
  if (isBest) c = 'best';
  else if (loss < 0.02) c = 'excellent';
  else if (loss < 0.05) c = 'good';
  else if (loss < 0.1) c = 'inaccuracy';
  else if (loss < 0.2) c = 'mistake';

  if (c === 'best' || c === 'excellent') {
    const sacrificed = sacrificedPiece(before, after, played);
    if (sacrificed && winAfter >= 0.45 && winBefore < 0.95) return ['brilliant', { type: 'sacrifice', kind: sacrificed }];
    if (
      isBest &&
      !before.isInCheck &&
      evaluation.secondScore &&
      expectedScore(evaluation.score) - expectedScore(evaluation.secondScore) >= 0.2 &&
      !isRecapture(played, previous?.move)
    ) {
      return ['great', none];
    }
    return [c, none];
  }
  if (
    (c === 'mistake' || c === 'blunder') &&
    previous &&
    !previous.isBook &&
    previous.expectedLoss >= 0.1 &&
    winAfter >= previous.moverWinBefore - 0.05
  ) {
    c = 'miss';
  }
  if (c === 'good') return ['good', none];
  return [c, explain(before, after, played, evaluation, evaluationAfter, isBest)];
}

function explain(
  before: Position,
  after: Position,
  played: PlayedMove,
  evaluation: PositionEvaluation,
  evaluationAfter: PositionEvaluation,
  isBest: boolean,
): MoveInsight {
  const mover = before.sideToMove;
  if (evaluationAfter.score.kind === 'mate' && evaluationAfter.score.value > 0) {
    return { type: 'allowsMate', moves: evaluationAfter.score.value };
  }
  if (evaluation.score.kind === 'mate' && evaluation.score.value > 0 && !isBest) {
    // A slower mate is no mistake worth explaining.
    if (evaluationAfter.score.kind === 'mate' && evaluationAfter.score.value < 0) return none;
    return { type: 'missedMate', moves: evaluation.score.value };
  }
  const capturedValue = played.captured ? pieceValue[played.captured.kind] : 0;
  const reply = evaluationAfter.pv[0];
  if (reply) {
    const victim = after.pieceAt(reply.slice(2, 4));
    if (victim && victim.side === mover && pieceValue[victim.kind] >= 3 && pieceValue[victim.kind] > capturedValue) {
      return { type: 'losesPiece', kind: victim.kind };
    }
  }
  const best = evaluation.pv[0];
  if (best) {
    const target = before.pieceAt(best.slice(2, 4));
    if (target && target.side !== mover && pieceValue[target.kind] >= 3 && capturedValue < pieceValue[target.kind]) {
      return { type: 'missedCapture', kind: target.kind };
    }
  }
  return none;
}

/** A piece (knight or more) the move leaves en prise that was safe before, worth at least two
 * pawns more than what the move captured. */
function sacrificedPiece(before: Position, after: Position, played: PlayedMove): PieceKind | null {
  const mover = before.sideToMove;
  const piecesBefore = before.pieces();
  const piecesAfter = after.pieces();
  const capturedValue = played.captured ? pieceValue[played.captured.kind] : 0;
  for (const [square, piece] of piecesAfter) {
    if (piece.side !== mover || piece.kind === 'king' || pieceValue[piece.kind] < 3) continue;
    if (!isHanging(square, piecesAfter)) continue;
    const origin = square === played.to ? played.from : square;
    if (piecesBefore.get(origin)?.side === mover && isHanging(origin, piecesBefore)) continue;
    if (pieceValue[piece.kind] - capturedValue >= 2) return piece.kind;
  }
  return null;
}

function isRecapture(played: PlayedMove, previous?: PlayedMove): boolean {
  if (!previous || !previous.captured || !played.captured) return false;
  return previous.to === played.to;
}

// MARK: - Attacks

const knightJumps = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
const kingSteps = [[1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1]];
const rookRays = [[1, 0], [-1, 0], [0, 1], [0, -1]];
const bishopRays = [[1, 1], [1, -1], [-1, 1], [-1, -1]];

const is = (piece: Piece | undefined, kind: PieceKind, side: Side) => piece?.kind === kind && piece.side === side;

/** Kinds of all `attacker` pieces attacking `square` (pins ignored). */
export function attackers(square: string, attacker: Side, pieces: Map<string, Piece>): PieceKind[] {
  const result: PieceKind[] = [];
  const pawnRank = attacker === 'white' ? -1 : 1;
  for (const df of [-1, 1]) {
    const s = offset(square, df, pawnRank);
    if (s && is(pieces.get(s), 'pawn', attacker)) result.push('pawn');
  }
  for (const [df, dr] of knightJumps) {
    const s = offset(square, df, dr);
    if (s && is(pieces.get(s), 'knight', attacker)) result.push('knight');
  }
  for (const [df, dr] of kingSteps) {
    const s = offset(square, df, dr);
    if (s && is(pieces.get(s), 'king', attacker)) result.push('king');
  }
  const sliders: [number[][], PieceKind[]][] = [
    [rookRays, ['rook', 'queen']],
    [bishopRays, ['bishop', 'queen']],
  ];
  for (const [rays, kinds] of sliders) {
    for (const [df, dr] of rays) {
      let s = offset(square, df, dr);
      while (s) {
        const piece = pieces.get(s);
        if (piece) {
          if (piece.side === attacker && kinds.includes(piece.kind)) result.push(piece.kind);
          break;
        }
        s = offset(s, df, dr);
      }
    }
  }
  return result;
}

/** The piece on `square` can be won: attacked and undefended, or attacked by a cheaper piece. */
export function isHanging(square: string, pieces: Map<string, Piece>): boolean {
  const piece = pieces.get(square);
  if (!piece || piece.kind === 'king') return false;
  const threats = attackers(square, opposite(piece.side), pieces);
  if (threats.length === 0) return false;
  if (attackers(square, piece.side, pieces).length === 0) return true;
  // A king cannot capture a defended piece.
  const values = threats.filter((k) => k !== 'king').map((k) => pieceValue[k]);
  if (values.length === 0) return false;
  return Math.min(...values) < pieceValue[piece.kind];
}

// MARK: - Accuracy and rating

/** lichess move accuracy from the mover's win percentages (0…100) before and after. */
export function moveAccuracy(winBefore: number, winAfter: number): number {
  if (winAfter >= winBefore) return 100;
  const difference = winBefore - winAfter;
  const raw = 103.1668100711649 * Math.exp(-0.04354415386753951 * difference) - 3.166924740191411;
  return Math.min(100, Math.max(0, raw + 1));
}

function standardDeviation(values: number[]): number {
  if (values.length === 0) return 0;
  const mean = values.reduce((a, b) => a + b, 0) / values.length;
  return Math.sqrt(values.reduce((a, v) => a + (v - mean) * (v - mean), 0) / values.length);
}

/** lichess game accuracy: mean of a volatility-weighted mean and the harmonic mean. */
export function gameAccuracy(w: number[], firstMover: Side): { white?: number; black?: number } {
  const moveCount = w.length - 1;
  if (moveCount < 1) return {};
  const windowSize = Math.min(8, Math.max(2, Math.floor(moveCount / 10)));
  const windows: number[][] = [];
  for (let i = 0; i < Math.max(0, Math.min(windowSize, w.length) - 2); i++) windows.push(w.slice(0, windowSize));
  if (w.length >= windowSize) {
    for (let start = 0; start <= w.length - windowSize; start++) windows.push(w.slice(start, start + windowSize));
  }
  const weights = windows.map((win) => Math.min(12, Math.max(0.5, standardDeviation(win))));
  const perSide: Record<Side, { accuracy: number; weight: number }[]> = { white: [], black: [] };
  for (let index = 0; index < Math.min(moveCount, weights.length); index++) {
    const side = index % 2 === 0 ? firstMover : opposite(firstMover);
    const accuracy =
      side === 'white' ? moveAccuracy(w[index], w[index + 1]) : moveAccuracy(100 - w[index], 100 - w[index + 1]);
    perSide[side].push({ accuracy, weight: weights[index] });
  }
  const combine = (values: { accuracy: number; weight: number }[]) => {
    if (values.length === 0) return undefined;
    const weightSum = values.reduce((a, v) => a + v.weight, 0);
    const weighted = values.reduce((a, v) => a + v.accuracy * v.weight, 0) / weightSum;
    const harmonic = values.length / values.reduce((a, v) => a + 1 / Math.max(v.accuracy, 0.000001), 0);
    return (weighted + harmonic) / 2;
  };
  return { white: combine(perSide.white), black: combine(perSide.black) };
}

/** Rough strength from the average centipawn loss: rating ≈ 3100 · e^(−0.01 · ACPL). */
export const ratingFromACPL = (acpl: number) => Math.round((3100 * Math.exp(-0.01 * acpl)) / 10) * 10;

function ratingFor(side: Side, reviews: MoveReview[], bookPlies: number): number | undefined {
  const sign = side === 'white' ? 1 : -1;
  const losses = reviews
    .filter((r) => r.side === side && r.ply >= bookPlies)
    .map((r) => Math.max(0, sign * cappedCentipawns(r.scoreBefore) - sign * cappedCentipawns(r.scoreAfter)));
  if (losses.length < 8) return undefined;
  return ratingFromACPL(losses.reduce((a, b) => a + b, 0) / losses.length);
}
