import { Position } from './position';
import type { GameStatus, PlayedMove } from './types';

/** A linear sequence of moves with a cursor for browsing. Playing a move while browsing an
 * earlier position replaces the rest of the line, unless it is the move that already follows.
 * Immutable: every change returns a new GameLine. */
export class GameLine {
  readonly moves: PlayedMove[];
  readonly positions: Position[];
  /** Number of moves applied to reach the shown position (0…moves.length). */
  readonly index: number;

  constructor(start: Position = Position.start(), moves: PlayedMove[] = [], positions?: Position[], index = 0) {
    this.positions = positions ?? [start];
    this.moves = moves;
    this.index = index;
  }

  /** A line from UCI moves (stops at the first illegal move), cursor at the end. */
  static fromMoves(start: Position, ucis: string[]): GameLine {
    const moves: PlayedMove[] = [];
    const positions = [start];
    for (const uci of ucis) {
      const step = positions[positions.length - 1].play(uci);
      if (!step) break;
      moves.push(step.played);
      positions.push(step.position);
    }
    return new GameLine(start, moves, positions, moves.length);
  }

  get start(): Position {
    return this.positions[0];
  }
  get current(): Position {
    return this.positions[this.index];
  }
  get lastMove(): PlayedMove | undefined {
    return this.index > 0 ? this.moves[this.index - 1] : undefined;
  }
  get canGoBack() {
    return this.index > 0;
  }
  get canGoForward() {
    return this.index < this.moves.length;
  }

  /** Status of the shown position, including threefold repetition. */
  get status(): GameStatus {
    const status = this.current.status;
    if (status.type !== 'ongoing') return status;
    const key = this.current.key;
    const count = this.positions.slice(0, this.index + 1).filter((p) => p.key === key).length;
    return count >= 3 ? { type: 'threefoldRepetition' } : status;
  }

  play(uci: string): { line: GameLine; played: PlayedMove } | null {
    if (this.canGoForward && this.moves[this.index].uci === uci) {
      return { line: this.go(this.index + 1), played: this.moves[this.index] };
    }
    const step = this.current.play(uci);
    if (!step) return null;
    const moves = [...this.moves.slice(0, this.index), step.played];
    const positions = [...this.positions.slice(0, this.index + 1), step.position];
    return { line: new GameLine(this.start, moves, positions, this.index + 1), played: step.played };
  }

  go(index: number): GameLine {
    const clamped = Math.max(0, Math.min(this.moves.length, index));
    return clamped === this.index ? this : new GameLine(this.start, this.moves, this.positions, clamped);
  }

  /** Drops every move after the shown position. */
  truncated(): GameLine {
    return new GameLine(this.start, this.moves.slice(0, this.index), this.positions.slice(0, this.index + 1), this.index);
  }

  get ucis(): string[] {
    return this.moves.map((m) => m.uci);
  }
}

export function statusIsOver(status: GameStatus) {
  return status.type !== 'ongoing';
}
