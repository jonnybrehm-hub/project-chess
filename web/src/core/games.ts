// Imported games from chess.com or pasted PGN. Port of ChessCore/GameRecord.swift and OpeningBook.swift.
import { Chess } from 'chess.js';
import { keyOfFEN, Position, START_KEY } from './position';
import { parsePGNGames, type PGNGame } from './pgn';
import type { Side } from './types';

export type TimeClass = 'bullet' | 'blitz' | 'rapid' | 'daily' | 'unknown';

/** Classifies a TimeControl tag such as "180+2" (estimate: base + 40 × increment). */
export function timeClassOf(timeControl?: string): TimeClass {
  if (!timeControl || timeControl === '-' || timeControl === '?') return 'unknown';
  if (timeControl.includes('/')) return 'daily';
  const parts = timeControl.split('+').map(Number);
  if (!Number.isFinite(parts[0])) return 'unknown';
  const estimate = parts[0] + 40 * (Number.isFinite(parts[1]) ? parts[1] : 0);
  return estimate < 180 ? 'bullet' : estimate < 600 ? 'blitz' : 'rapid';
}

export type Termination =
  | 'checkmate'
  | 'resignation'
  | 'timeout'
  | 'abandoned'
  | 'agreement'
  | 'repetition'
  | 'stalemate'
  | 'insufficientMaterial'
  | 'fiftyMoves'
  | 'timeoutVsInsufficient';

const chessComCodes: Record<string, Termination> = {
  checkmated: 'checkmate',
  resigned: 'resignation',
  timeout: 'timeout',
  abandoned: 'abandoned',
  agreed: 'agreement',
  repetition: 'repetition',
  stalemate: 'stalemate',
  insufficient: 'insufficientMaterial',
  '50move': 'fiftyMoves',
  timevsinsufficient: 'timeoutVsInsufficient',
};

/** Reads texts like "Hikaru won by resignation". */
export function terminationFromText(text: string): Termination | undefined {
  const l = text.toLowerCase();
  if (l.includes('checkmate')) return 'checkmate';
  if (l.includes('resign')) return 'resignation';
  if (l.includes('insufficient') && l.includes('time')) return 'timeoutVsInsufficient';
  if (l.includes('time')) return 'timeout';
  if (l.includes('abandon')) return 'abandoned';
  if (l.includes('agreement')) return 'agreement';
  if (l.includes('repetition')) return 'repetition';
  if (l.includes('stalemate')) return 'stalemate';
  if (l.includes('insufficient')) return 'insufficientMaterial';
  if (l.includes('50') || l.includes('fifty')) return 'fiftyMoves';
  return undefined;
}

export interface Opening {
  eco: string;
  name: string;
}

/** The main name without the variation, e.g. "Italian Game". */
export const openingFamily = (o: Opening) => o.name.split(':')[0].trim();

export interface GameRecord {
  id: string;
  source: 'chessCom' | 'pgn';
  url?: string;
  white: string;
  black: string;
  whiteElo?: number;
  blackElo?: number;
  /** "1-0", "0-1", "1/2-1/2" or "*". */
  result: string;
  termination?: Termination;
  timeClass: TimeClass;
  timeControl?: string;
  /** Milliseconds since 1970. */
  date: number;
  /** Undefined for the standard start position. */
  startFEN?: string;
  moves: string[];
  clocks: (number | null)[];
  opening?: Opening;
  bookPlies: number;
}

export const recordStart = (g: GameRecord) => (g.startFEN && Position.fromFEN(g.startFEN)) || Position.start();

export function winnerOf(result: string): Side | null {
  return result === '1-0' ? 'white' : result === '0-1' ? 'black' : null;
}

/** Stable 64-bit FNV-1a hash as hex, so pasting the same game twice gives the same id. */
export function fnv1a(text: string): string {
  let hash = 0xcbf29ce484222325n;
  for (const byte of new TextEncoder().encode(text)) {
    hash ^= BigInt(byte);
    hash = (hash * 0x100000001b3n) & 0xffffffffffffffffn;
  }
  return hash.toString(16);
}

/** chess.com links end with the game's UUID. */
export function chessComID(link?: string): string | undefined {
  if (!link || !link.includes('chess.com')) return undefined;
  const last = link.split('/').pop() ?? '';
  return last.length === 36 && last.split('-').length === 5 ? last : undefined;
}

function dateFromTags(tags: Record<string, string>): number | undefined {
  const day = tags.UTCDate ?? tags.Date ?? tags.EndDate;
  if (!day || day.includes('?')) return undefined;
  const time = tags.UTCTime ?? tags.EndTime ?? '12:00:00';
  const d = /^(\d{4})\.(\d{2})\.(\d{2})$/.exec(day);
  const t = /^(\d{1,2}):(\d{2}):(\d{2})/.exec(time);
  if (!d || !t) return undefined;
  return Date.UTC(+d[1], +d[2] - 1, +d[3], +t[1], +t[2], +t[3]);
}

function recordFromPGN(game: PGNGame, source: GameRecord['source'], book: OpeningBook | null): GameRecord {
  const tags = game.tags;
  const white = tags.White ?? '?';
  const black = tags.Black ?? '?';
  const match = book?.match(game.start, game.moves);
  const elo = (value?: string) => (value && /^\d+$/.test(value) ? Number(value) : undefined);
  return {
    id:
      chessComID(tags.Link) ??
      'pgn-' + fnv1a(`${white}|${black}|${tags.Date ?? ''}|${game.start.fen}|${game.moves.join(' ')}`),
    source,
    url: tags.Link ?? (tags.Site?.startsWith('http') ? tags.Site : undefined),
    white,
    black,
    whiteElo: elo(tags.WhiteElo),
    blackElo: elo(tags.BlackElo),
    result: game.result,
    termination: tags.Termination ? terminationFromText(tags.Termination) : undefined,
    timeClass: timeClassOf(tags.TimeControl),
    timeControl: tags.TimeControl,
    date: dateFromTags(tags) ?? Date.now(),
    startFEN: game.start.isStandardStart ? undefined : game.start.fen,
    moves: game.moves,
    clocks: game.clocks,
    opening: match?.opening,
    bookPlies: match?.bookPlies ?? 0,
  };
}

/** Records from PGN text (any number of games); games without moves are skipped. */
export function recordsFromPGN(text: string, book: OpeningBook | null): GameRecord[] {
  return parsePGNGames(text)
    .filter((g) => g.moves.length > 0)
    .map((g) => recordFromPGN(g, 'pgn', book));
}

// MARK: - chess.com (https://www.chess.com/news/view/published-data-api)

export function archivesURL(username: string): string | null {
  const name = username.trim().toLowerCase();
  if (!name || !/^[\p{L}\p{N}_-]+$/u.test(name)) return null;
  return `https://api.chess.com/pub/player/${encodeURIComponent(name)}/games/archives`;
}

interface ChessComPlayer {
  rating?: number;
  result?: string;
  username?: string;
}

interface ChessComGame {
  url?: string;
  pgn?: string;
  time_control?: string;
  end_time?: number;
  uuid?: string;
  time_class?: string;
  rules?: string;
  white: ChessComPlayer;
  black: ChessComPlayer;
}

/** Standard-chess games of one monthly archive; variants and aborted games are skipped. */
export function gamesFromArchive(json: { games?: ChessComGame[] }, book: OpeningBook | null): GameRecord[] {
  const result: GameRecord[] = [];
  for (const game of json.games ?? []) {
    if ((game.rules && game.rules !== 'chess') || game.white.result === 'aborted' || game.black.result === 'aborted') {
      continue;
    }
    const parsed = game.pgn ? parsePGNGames(game.pgn)[0] : undefined;
    if (!parsed || parsed.moves.length === 0) continue;
    const record = recordFromPGN(parsed, 'chessCom', book);
    if (game.uuid) record.id = game.uuid;
    record.url = game.url ?? record.url;
    record.white = game.white.username ?? record.white;
    record.black = game.black.username ?? record.black;
    record.whiteElo = game.white.rating ?? record.whiteElo;
    record.blackElo = game.black.rating ?? record.blackElo;
    if (game.end_time) record.date = game.end_time * 1000;
    record.timeControl = game.time_control ?? record.timeControl;
    if (game.time_class && ['bullet', 'blitz', 'rapid', 'daily'].includes(game.time_class)) {
      record.timeClass = game.time_class as TimeClass;
    }
    const codes = [game.white.result, game.black.result].filter((c): c is string => !!c && c !== 'win');
    const termination = codes.map((c) => chessComCodes[c]).find(Boolean);
    if (termination) record.termination = termination;
    result.push(record);
  }
  return result;
}

// MARK: - Opening book (lichess chess-openings, CC0)

export class OpeningBook {
  private readonly positions = new Set<string>();
  private readonly named = new Map<string, Opening>();
  /** Lines whose moves could not be read (should be zero). */
  readonly unreadableLines: number;

  /** `tsv` has the columns eco, name and pgn (a header row is skipped). */
  constructor(tsv: string) {
    const entries: { opening: Opening; sans: string[] }[] = [];
    for (const line of tsv.split(/\r?\n/)) {
      const columns = line.split('\t');
      if (columns.length < 3 || columns[0] === 'eco') continue;
      const sans = columns[2].split(' ').filter((t) => t && !t.endsWith('.'));
      entries.push({ opening: { eco: columns[0], name: columns[1] }, sans });
    }
    // Sorted lines share their common prefix; one chess.js instance follows them with undo.
    entries.sort((a, b) => compareLines(a.sans, b.sans));
    const chess = new Chess();
    const stack: string[] = [];
    let failures = 0;
    for (const entry of entries) {
      let common = 0;
      while (common < stack.length && common < entry.sans.length && stack[common] === entry.sans[common]) common++;
      while (stack.length > common) {
        chess.undo();
        stack.pop();
      }
      let complete = true;
      for (const san of entry.sans.slice(common)) {
        try {
          chess.move(san);
        } catch {
          complete = false;
          break;
        }
        stack.push(san);
        this.positions.add(keyOfFEN(chess.fen()));
      }
      if (complete && stack.length > 0) {
        const key = keyOfFEN(chess.fen());
        if (!this.named.has(key)) this.named.set(key, entry.opening);
      } else if (!complete) {
        failures++;
        chess.reset();
        stack.length = 0;
      }
    }
    this.unreadableLines = failures;
  }

  get count() {
    return this.named.size;
  }

  contains(position: Position) {
    return this.positions.has(position.key);
  }

  openingAt(position: Position): Opening | undefined {
    return this.named.get(position.key);
  }

  /** Follows a game from the standard start while it stays in book. */
  match(start: Position, moves: string[]): { opening?: Opening; bookPlies: number } {
    if (start.key !== START_KEY) return { bookPlies: 0 };
    let position = start;
    let opening: Opening | undefined;
    let plies = 0;
    for (const uci of moves) {
      const next = position.playing(uci);
      if (!next || !this.contains(next)) break;
      position = next;
      plies++;
      opening = this.openingAt(position) ?? opening;
    }
    return { opening, bookPlies: plies };
  }
}

function compareLines(a: string[], b: string[]): number {
  for (let i = 0; i < Math.min(a.length, b.length); i++) {
    if (a[i] !== b[i]) return a[i] < b[i] ? -1 : 1;
  }
  return a.length - b.length;
}
