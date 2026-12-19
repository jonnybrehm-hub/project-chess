// Imported games and their reviews, stored in IndexedDB in this browser only.
import { signal } from '@preact/signals';
import {
  archivesURL,
  gamesFromArchive,
  OpeningBook,
  recordsFromPGN,
  recordStart,
  type GameRecord,
} from '../core/games';
import { buildReport, reportPuzzles, type GameReport, type MistakePuzzle, type PositionEvaluation } from '../core/review';
import type { Side } from '../core/types';
import { settings } from './settings';

export interface StoredGame extends GameRecord {
  review?: { evaluations: PositionEvaluation[]; depth: number; date: number };
}

export const games = signal<StoredGame[]>([]);
export const gamesLoaded = signal(false);

// MARK: - IndexedDB

let database: Promise<IDBDatabase> | null = null;

function db(): Promise<IDBDatabase> {
  database ??= new Promise((resolve, reject) => {
    const request = indexedDB.open('project-chess', 1);
    request.onupgradeneeded = () => request.result.createObjectStore('games', { keyPath: 'id' });
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  return database;
}

async function transaction(mode: IDBTransactionMode, work: (store: IDBObjectStore) => void): Promise<void> {
  const tx = (await db()).transaction('games', mode);
  work(tx.objectStore('games'));
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

const sortByDate = (list: StoredGame[]) => [...list].sort((a, b) => b.date - a.date);

export async function loadGames() {
  if (gamesLoaded.value) return;
  const tx = (await db()).transaction('games', 'readonly');
  const request = tx.objectStore('games').getAll();
  request.onsuccess = () => {
    games.value = sortByDate(request.result as StoredGame[]);
    gamesLoaded.value = true;
  };
}

/** Adds new games; returns the ids of the games that were not known yet, newest first. */
export async function addGames(records: GameRecord[]): Promise<string[]> {
  const known = new Set(games.value.map((g) => g.id));
  const fresh: StoredGame[] = [];
  for (const record of records) {
    if (known.has(record.id)) continue;
    known.add(record.id);
    fresh.push(record);
  }
  if (fresh.length === 0) return [];
  await transaction('readwrite', (store) => fresh.forEach((g) => store.put(g)));
  games.value = sortByDate([...games.value, ...fresh]);
  return sortByDate(fresh).map((g) => g.id);
}

export async function saveReview(id: string, evaluations: PositionEvaluation[], depth: number) {
  const game = games.value.find((g) => g.id === id);
  if (!game) return;
  const updated: StoredGame = { ...game, review: { evaluations, depth, date: Date.now() } };
  await transaction('readwrite', (store) => store.put(updated));
  games.value = games.value.map((g) => (g.id === id ? updated : g));
}

export async function deleteGame(id: string) {
  await transaction('readwrite', (store) => store.delete(id));
  games.value = games.value.filter((g) => g.id !== id);
}

// MARK: - Derived data

/** The owner's side, from the chess.com username in Settings. */
export function userSide(game: GameRecord): Side | null {
  const name = settings.value.chessComUsername.trim().toLowerCase();
  if (!name) return null;
  if (game.white.toLowerCase() === name) return 'white';
  if (game.black.toLowerCase() === name) return 'black';
  return null;
}

const reports = new Map<string, { evaluations: PositionEvaluation[]; report: GameReport | null }>();

export function gameReport(game: StoredGame): GameReport | null {
  if (!game.review) return null;
  const cached = reports.get(game.id);
  if (cached && cached.evaluations === game.review.evaluations) return cached.report;
  const report = buildReport(recordStart(game), game.moves, game.review.evaluations, game.bookPlies);
  reports.set(game.id, { evaluations: game.review.evaluations, report });
  return report;
}

/** Mistakes of the owner (or of both sides if the owner's side is unknown) as puzzles. */
export function gamePuzzles(game: StoredGame): MistakePuzzle[] {
  const report = gameReport(game);
  if (!report || !game.review) return [];
  return reportPuzzles(report, game.id, userSide(game), game.review.evaluations, recordStart(game));
}

// MARK: - Opening book

let book: Promise<OpeningBook | null> | null = null;

export function openingBook(): Promise<OpeningBook | null> {
  book ??= fetch(`${import.meta.env.BASE_URL}data/openings.tsv`)
    .then((r) => (r.ok ? r.text() : Promise.reject()))
    .then((text) => new OpeningBook(text))
    .catch(() => null);
  return book;
}

// MARK: - Import

export type ImportError = 'invalidUsername' | 'userNotFound' | 'rateLimited' | 'network' | 'noGamesInPGN';
export type ImportStatus =
  | { state: 'idle' }
  | { state: 'running' }
  | { state: 'finished'; added: number }
  | { state: 'failed'; error: ImportError };

export const importStatus = signal<ImportStatus>({ state: 'idle' });

async function fetchJSON(url: string): Promise<unknown> {
  let response: Response;
  try {
    response = await fetch(url);
  } catch {
    throw 'network';
  }
  if (response.status === 404 || response.status === 410) throw 'userNotFound';
  if (response.status === 429) throw 'rateLimited';
  if (!response.ok) throw 'network';
  return response.json();
}

/** Loads new games from chess.com (`older`: the month before the oldest loaded one). */
export async function importChessCom(username: string, older: boolean): Promise<string[]> {
  if (importStatus.value.state === 'running') return [];
  importStatus.value = { state: 'running' };
  try {
    const url = archivesURL(username);
    if (!url) throw 'invalidUsername';
    const archives = ((await fetchJSON(url)) as { archives?: string[] }).archives ?? [];
    const stateKey = 'projectChess.chesscom.loadedArchives.' + username.trim().toLowerCase();
    const loaded = new Set<string>(JSON.parse(localStorage.getItem(stateKey) ?? '[]'));
    const oldest = archives.findIndex((a) => loaded.has(a));
    let newest = -1;
    archives.forEach((a, i) => loaded.has(a) && (newest = i));
    let targets: string[];
    if (older && oldest >= 0) targets = oldest > 0 ? [archives[oldest - 1]] : [];
    else if (newest >= 0) targets = archives.slice(newest);
    else targets = archives.slice(-3);
    const bookValue = await openingBook();
    const added: string[] = [];
    for (const archive of [...targets].reverse()) {
      const json = (await fetchJSON(archive)) as Parameters<typeof gamesFromArchive>[0];
      added.push(...(await addGames(gamesFromArchive(json, bookValue))));
      loaded.add(archive);
      localStorage.setItem(stateKey, JSON.stringify([...loaded]));
    }
    importStatus.value = { state: 'finished', added: added.length };
    return added;
  } catch (error) {
    importStatus.value = { state: 'failed', error: typeof error === 'string' ? (error as ImportError) : 'network' };
    return [];
  }
}

export async function importPGN(text: string): Promise<string[]> {
  importStatus.value = { state: 'running' };
  const records = recordsFromPGN(text, await openingBook());
  if (records.length === 0) {
    importStatus.value = { state: 'failed', error: 'noGamesInPGN' };
    return [];
  }
  const added = await addGames(records);
  importStatus.value = { state: 'finished', added: added.length };
  return added;
}
