// Basic chess types, mirroring ChessCore/Types.swift. Squares are names like "e4", moves UCI strings.

export type Side = 'white' | 'black';
export type PieceKind = 'pawn' | 'knight' | 'bishop' | 'rook' | 'queen' | 'king';

export interface Piece {
  kind: PieceKind;
  side: Side;
}

export const opposite = (side: Side): Side => (side === 'white' ? 'black' : 'white');

/** Usual material value in pawns. */
export const pieceValue: Record<PieceKind, number> = {
  pawn: 1,
  knight: 3,
  bishop: 3,
  rook: 5,
  queen: 9,
  king: 0,
};

/** Pieces a pawn may promote to, most common first. */
export const promotionChoices: PieceKind[] = ['queen', 'knight', 'rook', 'bishop'];

export const letterOfKind: Record<PieceKind, string> = {
  pawn: 'p',
  knight: 'n',
  bishop: 'b',
  rook: 'r',
  queen: 'q',
  king: 'k',
};

export const kindOfLetter: Record<string, PieceKind> = {
  p: 'pawn',
  n: 'knight',
  b: 'bishop',
  r: 'rook',
  q: 'queen',
  k: 'king',
};

/** 0-based file (a = 0) and rank (first rank = 0). */
export const fileOf = (square: string) => square.charCodeAt(0) - 97;
export const rankOf = (square: string) => square.charCodeAt(1) - 49;

export function squareAt(file: number, rank: number): string | null {
  if (file < 0 || file > 7 || rank < 0 || rank > 7) return null;
  return String.fromCharCode(97 + file) + String(rank + 1);
}

export function offset(square: string, df: number, dr: number): string | null {
  return squareAt(fileOf(square) + df, rankOf(square) + dr);
}

export const isSquare = (text: string) => /^[a-h][1-8]$/.test(text);

/** Parses UCI like "e2e4" or "e7e8q". */
export function parseUCI(uci: string): { from: string; to: string; promotion?: PieceKind } | null {
  const match = /^([a-h][1-8])([a-h][1-8])([qrbn]?)$/.exec(uci);
  if (!match) return null;
  return { from: match[1], to: match[2], promotion: match[3] ? kindOfLetter[match[3]] : undefined };
}

/** A move played in a concrete position, with everything the UI needs. */
export interface PlayedMove {
  uci: string;
  from: string;
  to: string;
  /** SAN in English notation, e.g. "Nxe5+". Use formatSAN for display. */
  san: string;
  piece: Piece;
  captured?: Piece;
  isCastle: boolean;
  givesCheck: boolean;
  isCheckmate: boolean;
}

export type GameStatus =
  | { type: 'ongoing' }
  | { type: 'checkmate'; winner: Side }
  | { type: 'stalemate' }
  | { type: 'insufficientMaterial' }
  | { type: 'fiftyMoveRule' }
  | { type: 'threefoldRepetition' };

/** Random numbers in [0, 1); injectable for tests. */
export type RandomSource = () => number;
