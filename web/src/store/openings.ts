// The repertoire (one book per side), practice cards, bundled lessons and move popularity.
// Saved in localStorage. The backup file has the same JSON shape as the iPhone app's
// repertoire.json, so both apps can exchange progress.
import { signal } from '@preact/signals';
import { FSRS, type CardState, type Rating } from '../core/fsrs';
import { loadLessons, type OpeningLesson } from '../core/lesson';
import { parsePGNTrees, type PGNMoveNode } from '../core/pgn';
import type { Position } from '../core/position';
import { MovePopularity, PracticePlanner, RepertoireBook, type RepertoireBookData } from '../core/repertoire';
import type { Side } from '../core/types';

/** New moves introduced per day in Practice. */
export const NEW_CARDS_PER_DAY = 10;

export interface OpeningsState {
  white: RepertoireBook;
  black: RepertoireBook;
  whiteCards: Record<string, CardState>;
  blackCards: Record<string, CardState>;
  newCardDay: string;
  newCardCount: number;
}

const KEY = 'projectChess.repertoire';

const emptyState = (): OpeningsState => ({
  white: new RepertoireBook('white'),
  black: new RepertoireBook('black'),
  whiteCards: {},
  blackCards: {},
  newCardDay: '',
  newCardCount: 0,
});

interface SavedState {
  white: RepertoireBookData;
  black: RepertoireBookData;
  whiteCards: Record<string, CardState>;
  blackCards: Record<string, CardState>;
  newCardDay: string;
  newCardCount: number;
}

function fromSaved(saved: SavedState): OpeningsState {
  return {
    white: RepertoireBook.from({ side: 'white', positions: saved.white?.positions ?? {} }),
    black: RepertoireBook.from({ side: 'black', positions: saved.black?.positions ?? {} }),
    whiteCards: saved.whiteCards ?? {},
    blackCards: saved.blackCards ?? {},
    newCardDay: saved.newCardDay ?? '',
    newCardCount: saved.newCardCount ?? 0,
  };
}

function load(): OpeningsState {
  try {
    const text = localStorage.getItem(KEY);
    return text ? fromSaved(JSON.parse(text)) : emptyState();
  } catch {
    return emptyState();
  }
}

export const openings = signal<OpeningsState>(load());
export const lessons = signal<OpeningLesson[]>([]);
export const lessonErrors = signal<string[]>([]);
export const popularity = signal<MovePopularity | null>(null);
export const openingsLoaded = signal(false);

function save(state: OpeningsState) {
  openings.value = state;
  localStorage.setItem(KEY, JSON.stringify(state));
}

let loading: Promise<void> | null = null;

export function loadOpenings(): Promise<void> {
  loading ??= (async () => {
    const base = import.meta.env.BASE_URL;
    const [lessonText, popularityText] = await Promise.all([
      fetch(`${base}data/lessons.pgn`).then((r) => (r.ok ? r.text() : '')).catch(() => ''),
      fetch(`${base}data/popularity.tsv`).then((r) => (r.ok ? r.text() : null)).catch(() => null),
    ]);
    const loaded = loadLessons(lessonText);
    lessons.value = loaded.lessons;
    lessonErrors.value = loaded.errors;
    popularity.value = popularityText ? new MovePopularity(popularityText) : null;
    openingsLoaded.value = true;
  })();
  return loading;
}

/** Local date like the iPhone app: "2026-12-19" without zero padding. */
function today(): string {
  const d = new Date();
  return `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}`;
}

// MARK: - Repertoire

export const bookOf = (side: Side) => (side === 'white' ? openings.value.white : openings.value.black);
export const cardsOf = (side: Side) => (side === 'white' ? openings.value.whiteCards : openings.value.blackCards);
export const hasRepertoire = () => !openings.value.white.isEmpty || !openings.value.black.isEmpty;

export function setBook(side: Side, book: RepertoireBook) {
  save({ ...openings.value, [side]: book });
}

/** Adds the moves of a lesson; returns the number of new moves. */
export function addLesson(lesson: OpeningLesson): number {
  const { book, added } = bookOf(lesson.side).merge(lesson.tree);
  setBook(lesson.side, book);
  return added;
}

export function useSuggestedRepertoire() {
  for (const lesson of lessons.value) addLesson(lesson);
}

/** Whether every move of the lesson is in the repertoire. */
export function containsLesson(lesson: OpeningLesson): boolean {
  const book = bookOf(lesson.side);
  const covered = (nodes: PGNMoveNode[], position: Position): boolean =>
    nodes.every((node) => {
      const next = position.playing(node.uci);
      return book.contains(node.uci, position) && next !== null && covered(node.children, next);
    });
  return covered(lesson.tree.moves, lesson.tree.start);
}

/** Merges PGN games into a book; null if nothing readable starts from the start position. */
export function importRepertoirePGN(text: string, side: Side): number | null {
  const trees = parsePGNTrees(text).filter((t) => t.start.isStandardStart && t.moves.length > 0);
  if (trees.length === 0) return null;
  let book = bookOf(side);
  let added = 0;
  for (const tree of trees) {
    const result = book.merge(tree);
    book = result.book;
    added += result.added;
  }
  setBook(side, book);
  return added;
}

export function clearSide(side: Side) {
  save({ ...openings.value, [side]: new RepertoireBook(side), [side === 'white' ? 'whiteCards' : 'blackCards']: {} });
}

// MARK: - Practice

export const planner = (side: Side, now = Date.now()) =>
  new PracticePlanner(bookOf(side), cardsOf(side), popularity.value, now);

export function newCardsLeftToday(): number {
  const state = openings.value;
  return state.newCardDay === today() ? Math.max(0, NEW_CARDS_PER_DAY - state.newCardCount) : NEW_CARDS_PER_DAY;
}

/** Records a practice answer for the card at `key`. */
export function reviewCard(key: string, side: Side, rating: Rating) {
  const state = openings.value;
  const field = side === 'white' ? 'whiteCards' : 'blackCards';
  const cards = { ...state[field] };
  const isNew = !cards[key];
  cards[key] = new FSRS().review(cards[key], rating, Date.now());
  let { newCardDay, newCardCount } = state;
  if (isNew) {
    if (newCardDay !== today()) {
      newCardDay = today();
      newCardCount = 0;
    }
    newCardCount++;
  }
  save({ ...state, [field]: cards, newCardDay, newCardCount });
}

/** Makes the card at `key` due now, e.g. after leaving the repertoire in a game. */
export function practiseSoon(key: string, side: Side) {
  const state = openings.value;
  const field = side === 'white' ? 'whiteCards' : 'blackCards';
  const now = Date.now();
  const existing = state[field][key];
  const card: CardState = existing
    ? { ...existing, due: now }
    : { stability: 0.5, difficulty: 6, due: now, lastReview: now, reps: 0, lapses: 0 };
  save({ ...state, [field]: { ...state[field], [key]: card } });
}

// MARK: - Backup file (shared with the iPhone app)

/** Seconds between 1970 and 2001-01-01, Apple's reference date used by Swift's JSONEncoder. */
const APPLE_EPOCH = 978_307_200;

const cardsToApple = (cards: Record<string, CardState>) =>
  Object.fromEntries(
    Object.entries(cards).map(([key, c]) => [key, { ...c, due: c.due / 1000 - APPLE_EPOCH, lastReview: c.lastReview / 1000 - APPLE_EPOCH }]),
  );

const cardsFromApple = (cards: Record<string, CardState> = {}) =>
  Object.fromEntries(
    Object.entries(cards).map(([key, c]) => [key, { ...c, due: (c.due + APPLE_EPOCH) * 1000, lastReview: (c.lastReview + APPLE_EPOCH) * 1000 }]),
  );

export function exportBackup(): string {
  const s = openings.value;
  return JSON.stringify({
    format: 'project-chess-openings',
    version: 1,
    exported: new Date().toISOString(),
    white: s.white.toJSON(),
    black: s.black.toJSON(),
    whiteCards: cardsToApple(s.whiteCards),
    blackCards: cardsToApple(s.blackCards),
    newCardDay: s.newCardDay,
    newCardCount: s.newCardCount,
  });
}

/** Replaces the repertoire and practice progress. False if the file is not a backup. */
export function importBackup(text: string): boolean {
  try {
    const data = JSON.parse(text);
    if (!data || typeof data !== 'object' || !data.white?.positions || !data.black?.positions) return false;
    save(
      fromSaved({
        white: data.white,
        black: data.black,
        whiteCards: cardsFromApple(data.whiteCards),
        blackCards: cardsFromApple(data.blackCards),
        newCardDay: data.newCardDay ?? '',
        newCardCount: data.newCardCount ?? 0,
      }),
    );
    return true;
  } catch {
    return false;
  }
}
