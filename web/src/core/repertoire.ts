// Opening repertoire, move popularity, practice planning, repertoire check and the training bot.
// Port of ChessCore/Repertoire.swift. RepertoireBookData has the same JSON shape as the iPhone app.
import { expectedScore, type EngineScore } from './engineScore';
import { isDue, type CardState } from './fsrs';
import { mergeText, textFromComments, type LocalizedText, type PGNMoveNode, type PGNTree } from './pgn';
import { Position } from './position';
import type { RandomSource, Side } from './types';

export interface BookMove {
  uci: string;
  /** English SAN. */
  san: string;
  note: LocalizedText;
}

export interface RepertoireBookData {
  side: Side;
  positions: Record<string, BookMove[]>;
}

/** The repertoire for one side, stored by position key so transpositions share moves.
 * At owner positions the first move is the main move. Immutable: changes return a new book. */
export class RepertoireBook {
  constructor(
    readonly side: Side,
    readonly positions: Record<string, BookMove[]> = {},
  ) {}

  static from(data: RepertoireBookData): RepertoireBook {
    return new RepertoireBook(data.side, data.positions ?? {});
  }

  toJSON(): RepertoireBookData {
    return { side: this.side, positions: this.positions };
  }

  get isEmpty() {
    return Object.keys(this.positions).length === 0;
  }

  moves(position: Position): BookMove[] {
    return this.positions[position.key] ?? [];
  }

  contains(uci: string, position: Position): boolean {
    return this.moves(position).some((m) => m.uci === uci);
  }

  /** Adds a move (merging the note). Null if the move is illegal. */
  add(uci: string, position: Position, note: LocalizedText = { texts: {} }): RepertoireBook | null {
    const step = position.play(uci);
    if (!step) return null;
    const key = position.key;
    const list = [...(this.positions[key] ?? [])];
    const index = list.findIndex((m) => m.uci === uci);
    if (index >= 0) list[index] = { ...list[index], note: mergeText(list[index].note, note) };
    else list.push({ uci, san: step.played.san, note });
    return new RepertoireBook(this.side, { ...this.positions, [key]: list });
  }

  /** Removes a move and every position that can no longer be reached. */
  remove(uci: string, position: Position): RepertoireBook {
    const key = position.key;
    const positions = { ...this.positions };
    const list = (positions[key] ?? []).filter((m) => m.uci !== uci);
    if (list.length > 0) positions[key] = list;
    else delete positions[key];
    return new RepertoireBook(this.side, positions).pruned();
  }

  makeMain(uci: string, position: Position): RepertoireBook {
    const key = position.key;
    const list = this.positions[key];
    const move = list?.find((m) => m.uci === uci);
    if (!list || !move) return this;
    return new RepertoireBook(this.side, { ...this.positions, [key]: [move, ...list.filter((m) => m !== move)] });
  }

  /** Adds every line of a PGN tree; returns the new book and the number of new moves. */
  merge(tree: PGNTree): { book: RepertoireBook; added: number } {
    const positions: Record<string, BookMove[]> = { ...this.positions };
    let added = 0;
    const walk = (nodes: PGNMoveNode[], position: Position) => {
      for (const node of nodes) {
        const step = position.play(node.uci);
        if (!step) continue;
        const key = position.key;
        const list = [...(positions[key] ?? [])];
        const note = textFromComments(node.comments);
        const index = list.findIndex((m) => m.uci === node.uci);
        if (index >= 0) list[index] = { ...list[index], note: mergeText(list[index].note, note) };
        else {
          list.push({ uci: node.uci, san: step.played.san, note });
          added++;
        }
        positions[key] = list;
        walk(node.children, step.position);
      }
    };
    walk(tree.moves, tree.start);
    return { book: new RepertoireBook(this.side, positions), added };
  }

  /** Positions with moves reachable from the start, each once, breadth-first. */
  reachablePositions(start: Position = Position.start()): Position[] {
    const result: Position[] = [];
    const seen = new Set([start.key]);
    const queue = [start];
    for (let i = 0; i < queue.length; i++) {
      const position = queue[i];
      const list = this.moves(position);
      if (list.length === 0) continue;
      result.push(position);
      for (const move of list) {
        const next = position.playing(move.uci);
        if (!next || seen.has(next.key)) continue;
        seen.add(next.key);
        queue.push(next);
      }
    }
    return result;
  }

  /** Positions where the owner has to find the move: one practice card each. */
  cardPositions(): Position[] {
    return this.reachablePositions().filter((p) => p.sideToMove === this.side);
  }

  pruned(): RepertoireBook {
    const keys = new Set(this.reachablePositions().map((p) => p.key));
    const positions: Record<string, BookMove[]> = {};
    for (const [key, list] of Object.entries(this.positions)) if (keys.has(key)) positions[key] = list;
    return new RepertoireBook(this.side, positions);
  }
}

/** How often club players choose each move (Tools/build-popularity.py). */
export class MovePopularity {
  private readonly table = new Map<string, { uci: string; count: number }[]>();

  /** Lines of "<position key>\t<uci>:<count> …"; lines starting with # are ignored. */
  constructor(tsv: string) {
    for (const line of tsv.split(/\r?\n/)) {
      if (!line || line.startsWith('#')) continue;
      const parts = line.split('\t');
      if (parts.length !== 2) continue;
      const entries = parts[1]
        .split(' ')
        .map((pair) => pair.split(':'))
        .filter((f) => f.length === 2 && /^\d+$/.test(f[1]))
        .map((f) => ({ uci: f[0], count: Number(f[1]) }));
      if (entries.length > 0) this.table.set(parts[0], entries);
    }
  }

  get positionCount() {
    return this.table.size;
  }

  /** Moves played in the position, most popular first. */
  moves(position: Position) {
    return this.table.get(position.key) ?? [];
  }

  /** Share (0…1) of games in which `uci` was played; undefined if the position is unknown. */
  share(uci: string, position: Position): number | undefined {
    const entries = this.moves(position);
    const total = entries.reduce((a, e) => a + e.count, 0);
    if (total === 0) return undefined;
    return (entries.find((e) => e.uci === uci)?.count ?? 0) / total;
  }

  total(position: Position): number {
    return this.moves(position).reduce((a, e) => a + e.count, 0);
  }
}

export interface DrillStep {
  position: Position;
  uci: string;
  san: string;
  /** The owner has to find this move; otherwise the app plays it. */
  isOwnerMove: boolean;
  /** Moves accepted as correct (all repertoire moves of the position). */
  accepted: string[];
  isNew: boolean;
  note: LocalizedText;
  cardKey: string;
}

export function weightedIndex(weights: number[], random: RandomSource): number {
  const total = weights.reduce((a, b) => a + b, 0);
  if (total <= 0) return 0;
  let value = random() * total;
  for (let i = 0; i < weights.length; i++) {
    if (value < weights[i]) return i;
    value -= weights[i];
  }
  return weights.length - 1;
}

/** Chooses practice lines: opponent replies follow the repertoire, weighted by how often club
 * players choose them, steering towards positions whose cards are due. */
export class PracticePlanner {
  constructor(
    readonly book: RepertoireBook,
    readonly cards: Record<string, CardState>,
    readonly popularity: MovePopularity | null,
    readonly now: number,
  ) {}

  counts(): { due: number; new: number } {
    let due = 0;
    let fresh = 0;
    for (const position of this.book.cardPositions()) {
      const card = this.cards[position.key];
      if (card) {
        if (isDue(card, this.now)) due++;
      } else fresh++;
    }
    return { due, new: fresh };
  }

  /** The next line, or null if nothing is due. With `onlyDue` false any line may come (free practice). */
  nextLine(includeNew: boolean, onlyDue: boolean, random: RandomSource): DrillStep[] | null {
    const memo = new Map<string, boolean>();
    const needsReview = (position: Position, depth: number): boolean => {
      const key = position.key;
      const known = memo.get(key);
      if (known !== undefined) return known;
      memo.set(key, false);
      const list = this.book.moves(position);
      let result = false;
      if (list.length > 0) {
        if (position.sideToMove === this.book.side) {
          const card = this.cards[key];
          result = card ? isDue(card, this.now) : includeNew;
        }
        if (depth < 80) {
          for (const move of list) {
            const next = position.playing(move.uci);
            if (next && needsReview(next, depth + 1)) result = true;
          }
        }
      }
      memo.set(key, result);
      return result;
    };

    const start = Position.start();
    if (onlyDue && !needsReview(start, 0)) return null;
    const steps: DrillStep[] = [];
    let position = start;
    const seen = new Set<string>();
    while (steps.length < 80 && !seen.has(position.key)) {
      seen.add(position.key);
      const list = this.book.moves(position);
      if (list.length === 0) break;
      const isOwner = position.sideToMove === this.book.side;
      let chosen: BookMove;
      if (isOwner) chosen = list[0];
      else {
        let candidates = list;
        if (onlyDue) {
          const needed = list.filter((m) => {
            const next = position.playing(m.uci);
            return next !== null && needsReview(next, 1);
          });
          if (needed.length > 0) candidates = needed;
        }
        chosen = candidates[weightedIndex(this.weights(candidates, position), random)];
      }
      const next = position.playing(chosen.uci);
      if (!next) break;
      steps.push({
        position,
        uci: chosen.uci,
        san: chosen.san,
        isOwnerMove: isOwner,
        accepted: isOwner ? list.map((m) => m.uci) : [chosen.uci],
        isNew: isOwner && !this.cards[position.key],
        note: chosen.note,
        cardKey: position.key,
      });
      position = next;
    }
    return steps.some((s) => s.isOwnerMove) ? steps : null;
  }

  /** Popularity weights; unknown or rare replies still come up now and then. */
  weights(moves: BookMove[], position: Position): number[] {
    const entries = this.popularity?.moves(position) ?? [];
    const total = entries.reduce((a, e) => a + e.count, 0);
    if (total === 0) return moves.map(() => 1);
    return moves.map((m) => Math.max((entries.find((e) => e.uci === m.uci)?.count ?? 0) / total, 0.03));
  }
}

export type RepertoireDeviation =
  | { type: 'ownerLeft'; ply: number; played: string; expected: string[] }
  | { type: 'opponentLeft'; ply: number; played: string }
  | { type: 'followed'; plies: number };

/** Compares a game from the standard start with the repertoire. Returns the deviation and
 * the position before the deviating move. */
export function checkRepertoire(book: RepertoireBook, moves: string[]): { deviation: RepertoireDeviation; position: Position } {
  let position = Position.start();
  for (let ply = 0; ply < moves.length; ply++) {
    const list = book.moves(position);
    if (list.length === 0) return { deviation: { type: 'followed', plies: ply }, position };
    const uci = moves[ply];
    if (!list.some((m) => m.uci === uci)) {
      const played = position.play(uci)?.played.san ?? uci;
      if (position.sideToMove === book.side) {
        return { deviation: { type: 'ownerLeft', ply, played, expected: list.map((m) => m.san) }, position };
      }
      return { deviation: { type: 'opponentLeft', ply, played }, position };
    }
    const next = position.playing(uci);
    if (!next) break;
    position = next;
  }
  return { deviation: { type: 'followed', plies: moves.length }, position };
}

/** Picks a move for the training bot from engine lines (scores from the bot's view):
 * the stronger the bot, the more often it picks the best move. */
export function botPick(candidates: { uci: string; score: EngineScore }[], elo: number, random: RandomSource): string | null {
  if (candidates.length === 0) return null;
  const expected = candidates.map((c) => expectedScore(c.score));
  const best = Math.max(...expected);
  const temperature = Math.max(0.015, (2600 - elo) / 12000);
  return candidates[weightedIndex(expected.map((e) => Math.exp(-(best - e) / temperature)), random)].uci;
}
