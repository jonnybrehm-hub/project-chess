// A legal chess position, wrapping chess.js like ChessPosition.swift wraps chesskit-swift.
// Immutable: playing a move returns a new Position.
import { Chess, type Move } from 'chess.js';
import {
  kindOfLetter,
  letterOfKind,
  parseUCI,
  type GameStatus,
  type Piece,
  type PlayedMove,
  type Side,
} from './types';
import { normalizeSAN } from './notation';

export const START_FEN = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/** FEN without move counters. chess.js only writes the en passant square when a capture is
 * possible, which matches the iPhone app's position keys and the popularity table. */
export const keyOfFEN = (fen: string) => fen.split(' ').slice(0, 4).join(' ');

export const START_KEY = keyOfFEN(START_FEN);

export class Position {
  private readonly chess: Chess;
  private movesCache?: Move[];

  private constructor(chess: Chess) {
    this.chess = chess;
  }

  static start(): Position {
    return new Position(new Chess());
  }

  /** Null for malformed FEN or positions without exactly one king per side. */
  static fromFEN(fen: string): Position | null {
    try {
      const chess = new Chess(fen.trim());
      let white = 0;
      let black = 0;
      for (const row of chess.board()) {
        for (const square of row) {
          if (square?.type === 'k') square.color === 'w' ? white++ : black++;
        }
      }
      return white === 1 && black === 1 ? new Position(chess) : null;
    } catch {
      return null;
    }
  }

  get fen(): string {
    return this.chess.fen();
  }

  /** Identifies a position for repetitions, the repertoire and opening lookups. */
  get key(): string {
    return keyOfFEN(this.chess.fen());
  }

  get isStandardStart(): boolean {
    return this.key === START_KEY;
  }

  get sideToMove(): Side {
    return this.chess.turn() === 'w' ? 'white' : 'black';
  }

  get halfmoveClock(): number {
    return Number(this.fen.split(' ')[4] ?? 0);
  }

  get fullmoveNumber(): number {
    return this.chess.moveNumber();
  }

  pieces(): Map<string, Piece> {
    const result = new Map<string, Piece>();
    for (const row of this.chess.board()) {
      for (const square of row) {
        if (square) {
          result.set(square.square, {
            kind: kindOfLetter[square.type],
            side: square.color === 'w' ? 'white' : 'black',
          });
        }
      }
    }
    return result;
  }

  pieceAt(square: string): Piece | undefined {
    const piece = this.chess.get(square as never);
    if (!piece) return undefined;
    return { kind: kindOfLetter[piece.type], side: piece.color === 'w' ? 'white' : 'black' };
  }

  get isInCheck(): boolean {
    return this.chess.inCheck();
  }

  /** Status of this position alone (repetition is tracked by GameLine). */
  get status(): GameStatus {
    if (this.chess.moves().length === 0) {
      return this.isInCheck
        ? { type: 'checkmate', winner: this.sideToMove === 'white' ? 'black' : 'white' }
        : { type: 'stalemate' };
    }
    if (this.chess.isInsufficientMaterial()) return { type: 'insufficientMaterial' };
    if (this.halfmoveClock >= 100) return { type: 'fiftyMoveRule' };
    return { type: 'ongoing' };
  }

  /** Slow (about 1 ms): only for the board and full move lists. */
  private verboseMoves(): Move[] {
    this.movesCache ??= this.chess.moves({ verbose: true });
    return this.movesCache;
  }

  /** All legal moves in UCI (promotions expanded to all four pieces). */
  legalMoves(): string[] {
    return this.verboseMoves().map((m) => m.from + m.to + (m.promotion ?? ''));
  }

  get legalMoveCount(): number {
    return this.chess.moves().length;
  }

  /** Destination squares per origin square, for the board. */
  dests(): Map<string, string[]> {
    const result = new Map<string, string[]>();
    for (const m of this.verboseMoves()) {
      const list = result.get(m.from) ?? [];
      if (!list.includes(m.to)) list.push(m.to);
      result.set(m.from, list);
    }
    return result;
  }

  isPromotion(from: string, to: string): boolean {
    const piece = this.chess.get(from as never);
    return piece?.type === 'p' && (to[1] === '8' || to[1] === '1') && (this.dests().get(from) ?? []).includes(to);
  }

  isLegal(uci: string): boolean {
    return this.play(uci) !== null;
  }

  /** Plays a move given in UCI. Promotions must name the piece. Null for illegal moves.
   * (chess.js's verbose move list is slow, so this plays the single move on a copy.) */
  play(uci: string): { position: Position; played: PlayedMove } | null {
    const parsed = parseUCI(uci);
    if (!parsed) return null;
    const piece = this.chess.get(parsed.from as never);
    if (!piece || piece.color !== this.chess.turn()) return null;
    const needsPromotion = piece.type === 'p' && parsed.to[1] === (piece.color === 'w' ? '8' : '1');
    if (needsPromotion !== (parsed.promotion !== undefined)) return null;
    const chess = new Chess(this.chess.fen());
    let m: Move;
    try {
      m = chess.move({ from: parsed.from, to: parsed.to, promotion: parsed.promotion && letterOfKind[parsed.promotion] });
    } catch {
      return null;
    }
    return { position: new Position(chess), played: playedMove(m) };
  }

  playing(uci: string): Position | null {
    return this.play(uci)?.position ?? null;
  }

  /** Finds the legal move for a SAN string (English letters, check signs optional). Also accepts
   * castling with zeros, "e8Q" without "=" and long forms like "Ng1-f3". Returns UCI. */
  moveFromSAN(san: string): string | null {
    const text = normalizeSAN(san);
    if (!text) return null;
    const chess = new Chess(this.chess.fen());
    try {
      const m = chess.move(text);
      // chess.js would read "e8" as a queen promotion; require the piece like the iPhone app.
      if (m.promotion && !/[NBRQnbrq]$/.test(text)) return null;
      return m.from + m.to + (m.promotion ?? '');
    } catch {
      return null;
    }
  }

  /** Converts UCI moves (e.g. an engine PV) into SAN. Stops at the first illegal move. */
  sanLine(uciMoves: string[], limit?: number): string[] {
    let position: Position = this;
    const result: string[] = [];
    for (const uci of uciMoves.slice(0, limit ?? uciMoves.length)) {
      const step = position.play(uci);
      if (!step) break;
      result.push(step.played.san);
      position = step.position;
    }
    return result;
  }

  /** Plays a list of SAN moves; null if one is illegal. */
  playingSANs(sans: string[]): Position | null {
    let position: Position | null = this;
    for (const san of sans) {
      const uci: string | null = position.moveFromSAN(san);
      position = uci ? position.playing(uci) : null;
      if (!position) return null;
    }
    return position;
  }
}

function playedMove(m: Move): PlayedMove {
  const side: Side = m.color === 'w' ? 'white' : 'black';
  return {
    uci: m.from + m.to + (m.promotion ?? ''),
    from: m.from,
    to: m.to,
    san: m.san,
    piece: { kind: kindOfLetter[m.piece], side },
    captured: m.captured ? { kind: kindOfLetter[m.captured], side: side === 'white' ? 'black' : 'white' } : undefined,
    isCastle: m.flags.includes('k') || m.flags.includes('q'),
    givesCheck: m.san.includes('+') || m.san.includes('#'),
    isCheckmate: m.san.includes('#'),
  };
}
