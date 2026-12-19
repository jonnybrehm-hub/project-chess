import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { cp, displayScore, mate, parseInfo, whitePerspective } from '../src/core/engineScore';
import { FSRS, Rating, RELEARN_DELAY } from '../src/core/fsrs';
import { gamesFromArchive, OpeningBook, recordsFromPGN, timeClassOf } from '../src/core/games';
import { GameLine } from '../src/core/gameLine';
import { lessonItems, lessonLines, loadLessons } from '../src/core/lesson';
import { formatSAN, numberedLine } from '../src/core/notation';
import { parsePGNGames, parsePGNTrees, textFor, textFromComments, treeLines } from '../src/core/pgn';
import { Position } from '../src/core/position';
import {
  botPick,
  checkRepertoire,
  MovePopularity,
  PracticePlanner,
  RepertoireBook,
} from '../src/core/repertoire';
import { buildReport, gameAccuracy, isHanging, moveAccuracy, puzzleVerdict, reportPuzzles, type PositionEvaluation } from '../src/core/review';

const resources = join(__dirname, '../../App/Resources');
const read = (path: string) => readFileSync(join(resources, path), 'utf8');

/** SplitMix64-like deterministic random numbers in [0, 1). */
function seeded(seed: number) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const position = (sans: string) => Position.start().playingSANs(sans.split(' ').filter(Boolean))!;
const tree = (pgn: string) => parsePGNTrees(pgn)[0];

describe('Position', () => {
  it('plays moves and builds keys like the iPhone app', () => {
    expect(position('e4').key).toBe('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -');
    expect(position('e4 d5 e5 f5').key.endsWith(' f6')).toBe(true);
    expect(Position.start().legalMoves()).toHaveLength(20);
    expect(Position.fromFEN('8/8/8/8/8/8/8/8 w - - 0 1')).toBeNull();
    expect(Position.fromFEN('not a fen')).toBeNull();
  });

  it('reads SAN variants', () => {
    const p = position('e4 e5 Nf3 Nc6 Bc4 Bc5');
    expect(p.moveFromSAN('0-0')).toBe('e1g1');
    expect(p.moveFromSAN('O-O+')).toBe('e1g1');
    expect(Position.start().moveFromSAN('Ng1-f3')).toBe('g1f3');
    const promo = Position.fromFEN('8/4P3/8/8/8/8/k7/4K3 w - - 0 1')!;
    expect(promo.moveFromSAN('e8Q')).toBe('e7e8q');
    expect(promo.moveFromSAN('e8=N')).toBe('e7e8n');
    expect(promo.moveFromSAN('e8')).toBeNull();
    expect(promo.isPromotion('e7', 'e8')).toBe(true);
  });

  it('reports captures, checks and mate', () => {
    const step = position('e4 e5 Qh5 Nc6 Bc4 Nf6').play('h5f7')!;
    expect(step.played.san).toBe('Qxf7#');
    expect(step.played.captured).toEqual({ kind: 'pawn', side: 'black' });
    expect(step.played.isCheckmate).toBe(true);
    expect(step.position.status).toEqual({ type: 'checkmate', winner: 'white' });
  });

  it('formats notation', () => {
    expect(formatSAN('Nxe5+', 'german')).toBe('Sxe5+');
    expect(formatSAN('exd8=Q', 'german')).toBe('exd8=D');
    expect(formatSAN('O-O', 'german')).toBe('O-O');
    expect(numberedLine(['Nf6', 'c4', 'g6'], 1, 'english')).toBe('1… Nf6 2. c4 g6');
  });

  it('detects threefold repetition in a game line', () => {
    let line = new GameLine();
    for (const uci of ['g1f3', 'g8f6', 'f3g1', 'f6g8', 'g1f3', 'g8f6', 'f3g1', 'f6g8']) line = line.play(uci)!.line;
    expect(line.status.type).toBe('threefoldRepetition');
    expect(line.go(2).play('b1c3')!.line.moves).toHaveLength(3);
  });
});

describe('Engine scores', () => {
  it('parses UCI info lines', () => {
    const info = parseInfo('info depth 18 seldepth 25 multipv 2 score cp -34 lowerbound nodes 1000 nps 5000 pv e7e5 g1f3')!;
    expect(info).toMatchObject({ depth: 18, multiPV: 2, score: cp(-34), bound: 'lower', pv: ['e7e5', 'g1f3'] });
    expect(parseInfo('info string NNUE loaded')).toBeNull();
    expect(parseInfo('info depth 5 score mate -3 pv a1a2')!.score).toEqual(mate(-3));
  });

  it('shows scores from White', () => {
    expect(displayScore(whitePerspective(cp(34), 'black'))).toBe('-0.34');
    expect(displayScore(mate(3))).toBe('M3');
    expect(displayScore(cp(0))).toBe('0.00');
  });
});

describe('Game review', () => {
  const ev = (score: number | string, pv: string[], second?: number): PositionEvaluation => ({
    score: typeof score === 'number' ? cp(score) : mate(Number(score.slice(1))),
    pv,
    depth: 16,
    secondScore: second === undefined ? undefined : cp(second),
    secondMove: second === undefined ? undefined : 'b1c3',
  });

  it('classifies moves by expected-score loss', () => {
    // 1.e4 (best) e5 (book-like but here engine) 2.Qh5?? hangs nothing yet; use a blunder: 2.Ba6??
    const moves = ['e2e4', 'e7e5', 'f1a6'];
    const evaluations = [ev(30, ['e2e4']), ev(-30, ['e7e5']), ev(30, ['g1f3']), ev(400, ['b8a6'])];
    const report = buildReport(Position.start(), moves, evaluations, 0)!;
    expect(report.moves.map((m) => m.classification)).toEqual(['best', 'best', 'blunder']);
    expect(report.moves[2].insight).toEqual({ type: 'losesPiece', kind: 'bishop' });
    expect(report.moves[2].bestLine).toEqual(['Nf3']);
    expect(report.accuracyWhite).toBeLessThan(report.accuracyBlack!);
    const puzzles = reportPuzzles(report, 'g', 'white', evaluations, Position.start());
    expect(puzzles).toHaveLength(1);
    expect(puzzles[0].goodMoves).toEqual(['g1f3']);
    expect(puzzleVerdict(puzzles[0], 'g1f3')).toEqual({ type: 'solved' });
    expect(puzzleVerdict(puzzles[0], 'd2d4', cp(-25))).toEqual({ type: 'alternative' });
    expect(puzzleVerdict(puzzles[0], 'a2a4', cp(300))?.type).toBe('wrong');
  });

  it('marks book moves, forced moves and great moves', () => {
    const moves = ['e2e4', 'e7e5'];
    const book = buildReport(Position.start(), moves, [ev(30, ['e2e4']), ev(-30, ['e7e5']), ev(30, ['g1f3'])], 2)!;
    expect(book.moves.every((m) => m.classification === 'book')).toBe(true);
    const great = buildReport(Position.start(), ['e2e4'], [ev(30, ['e2e4'], -300), ev(-30, ['e7e5'])], 0)!;
    expect(great.moves[0].classification).toBe('great');
  });

  it('computes lichess accuracy', () => {
    expect(moveAccuracy(50, 50)).toBe(100);
    expect(moveAccuracy(80, 30)).toBeCloseTo(9.53, 1);
    const steady = gameAccuracy([50, 50, 50, 50, 50], 'white');
    expect(steady.white).toBeCloseTo(100, 5);
    expect(steady.black).toBeCloseTo(100, 5);
  });

  it('finds hanging pieces', () => {
    const p = position('e4 e5 Nf3 Nc6 Bb5 a6');
    expect(isHanging('b5', p.pieces())).toBe(true);
    expect(isHanging('e5', p.pieces())).toBe(false);
  });
});

describe('PGN', () => {
  it('reads games with clocks and errors', () => {
    const [game, broken] = parsePGNGames(
      '[White "A"]\n[Black "B"]\n\n1. e4 {[%clk 0:04:58.1]} e5 {[%clk 0:04:57]} (1... c5) 2. Nf3 1-0\n\n[White "C"]\n1. e4 e4 *',
    );
    expect(game.moves).toEqual(['e2e4', 'e7e5', 'g1f3']);
    expect(game.clocks).toEqual([298.1, 297, null]);
    expect(game.result).toBe('1-0');
    expect(broken.error).toContain('Illegal move e4');
  });

  it('turns variations into siblings and merges repeated moves', () => {
    const t = tree('1. e4 (1. d4 d5) (1. e4 c5) 1... e5 2. Nf3 (2. Nc3) (2. Nf3 Nc6) *');
    expect(t.moves.map((m) => m.san)).toEqual(['e4', 'd4']);
    // Children keep the order of first appearance: c5 (from a variation) comes before e5.
    const e5 = t.moves[0].children.find((m) => m.san === 'e5')!;
    expect(e5.children.map((m) => m.san)).toEqual(['Nf3', 'Nc3']);
    expect(treeLines(t.moves).map((l) => l.map((n) => n.san).join(' '))).toEqual([
      'e4 c5',
      'e4 e5 Nf3 Nc6',
      'e4 e5 Nc3',
      'd4 d5',
    ]);
  });

  it('keeps comments by language and skips illegal variations', () => {
    const t = tree('{start} 1. e4 {en: King pawn} {de: Königsbauer} e5 (1... e4) 2. Nf3 *');
    expect(t.startComments).toEqual(['start']);
    const text = textFromComments(t.moves[0].comments);
    expect(textFor(text, 'de')).toBe('Königsbauer');
    expect(textFor(text, 'fr')).toBe('King pawn');
    expect(t.error).toContain('Illegal move');
    expect(t.moves[0].children[0].children[0].san).toBe('Nf3');
  });
});

describe('Repertoire', () => {
  const white = () => new RepertoireBook('white').merge(tree('1. d4 d5 (1... Nf6 2. Bf4 g6 3. e3) 2. Bf4 Nf6 3. e3 *')).book;

  it('merges trees, shares transpositions and counts cards', () => {
    const { book, added } = new RepertoireBook('white').merge(tree('1. d4 d5 (1... Nf6 2. Bf4 g6 3. e3) 2. Bf4 Nf6 3. e3 *'));
    expect(added).toBe(9);
    expect(book.cardPositions()).toHaveLength(5);
    const again = book.merge(tree('1. d4 Nf6 2. Bf4 d5 3. e3 *'));
    expect(again.added).toBe(1);
    expect(again.book.moves(position('d4 Nf6 Bf4 d5'))[0].san).toBe('e3');
  });

  it('removes moves and prunes unreachable positions', () => {
    const book = white().remove('d7d5', position('d4'));
    expect(book.moves(position('d4 d5'))).toHaveLength(0);
    expect(book.moves(position('d4 Nf6'))).toHaveLength(1);
    expect(RepertoireBook.from(JSON.parse(JSON.stringify(book))).positions).toEqual(book.positions);
    expect(book.add('a2a5', Position.start())).toBeNull();
    const two = book.add('c2c4', Position.start())!.makeMain('c2c4', Position.start());
    expect(two.moves(Position.start()).map((m) => m.san)).toEqual(['c4', 'd4']);
  });

  it('checks games against the repertoire', () => {
    const book = white();
    expect(checkRepertoire(book, ['d2d4', 'd7d5', 'c2c4']).deviation).toEqual({
      type: 'ownerLeft', ply: 2, played: 'c4', expected: ['Bf4'],
    });
    expect(checkRepertoire(book, ['d2d4', 'e7e6']).deviation).toEqual({ type: 'opponentLeft', ply: 1, played: 'e6' });
    expect(checkRepertoire(book, ['d2d4', 'd7d5', 'c1f4', 'g8f6', 'e2e3', 'c7c5']).deviation).toEqual({ type: 'followed', plies: 5 });
  });

  it('plans practice lines by popularity and due cards', () => {
    const popularity = new MovePopularity(
      `${position('d4').key}\td7d5:900 g8f6:100\n`,
    );
    const book = white();
    const planner = new PracticePlanner(book, {}, popularity, Date.now());
    expect(planner.counts()).toEqual({ due: 0, new: 5 });
    const random = seeded(7);
    let d5 = 0;
    for (let i = 0; i < 1000; i++) if (planner.nextLine(true, true, random)![1].uci === 'd7d5') d5++;
    expect(d5).toBeGreaterThan(840);
    expect(d5).toBeLessThan(960);
    expect(planner.nextLine(false, true, random)).toBeNull();
    expect(planner.nextLine(false, false, random)).not.toBeNull();
    // Only the Nf6 line is due: the planner steers there.
    const now = Date.now();
    const fsrs = new FSRS();
    const cards: Record<string, ReturnType<FSRS['review']>> = {};
    for (const p of book.cardPositions()) cards[p.key] = fsrs.review(undefined, Rating.good, now);
    cards[position('d4 Nf6').key] = { ...cards[position('d4 Nf6').key], due: now - 1 };
    const steered = new PracticePlanner(book, cards, popularity, now).nextLine(false, true, random)!;
    expect(steered.map((s) => s.san).slice(0, 3)).toEqual(['d4', 'Nf6', 'Bf4']);
  });

  it('lets strong bots pick the best move', () => {
    const random = seeded(3);
    let best = 0;
    for (let i = 0; i < 200; i++) {
      if (botPick([{ uci: 'a', score: cp(50) }, { uci: 'b', score: cp(-200) }], 2200, random) === 'a') best++;
    }
    expect(best).toBeGreaterThan(190);
  });
});

describe('FSRS', () => {
  const fsrs = new FSRS();
  const now = Date.UTC(2026, 0, 1);
  it('schedules new cards', () => {
    const card = fsrs.review(undefined, Rating.good, now);
    expect(card.stability).toBeCloseTo(3.173, 6);
    expect(card.difficulty).toBeCloseTo(7.1949 - Math.exp(1.069) + 1, 6);
    expect((card.due - now) / 86_400_000).toBe(3);
    expect(fsrs.review(undefined, Rating.again, now).due - now).toBe(RELEARN_DELAY);
  });
  it('has 90 % retrievability after the stability', () => {
    expect(fsrs.retrievability(5, 5)).toBeCloseTo(0.9, 6);
  });
  it('grows intervals on success and shrinks them on lapses', () => {
    let card = fsrs.review(undefined, Rating.good, now);
    for (let i = 0; i < 4; i++) card = fsrs.review(card, Rating.good, card.due);
    expect((card.due - card.lastReview) / 86_400_000).toBeGreaterThan(20);
    const lapse = fsrs.review(card, Rating.again, card.due);
    expect(lapse.stability).toBeLessThan(card.stability);
    expect(lapse.lapses).toBe(1);
    const first = fsrs.review(undefined, Rating.good, now);
    const hard = fsrs.review(first, Rating.hard, first.due);
    const good = fsrs.review(first, Rating.good, first.due);
    const easy = fsrs.review(first, Rating.easy, first.due);
    expect(hard.due).toBeLessThan(good.due);
    expect(good.due).toBeLessThan(easy.due);
  });
});

describe('Bundled data', () => {
  it('loads every lesson in both languages with one owner move per position', () => {
    const { lessons, errors } = loadLessons(read('Openings/lessons.pgn'));
    expect(errors).toEqual([]);
    expect(lessons.length).toBeGreaterThanOrEqual(10);
    expect(new Set(lessons.map((l) => l.id)).size).toBe(lessons.length);
    for (const side of ['white', 'black'] as const) {
      let book = new RepertoireBook(side);
      for (const lesson of lessons.filter((l) => l.side === side)) book = book.merge(lesson.tree).book;
      for (const p of book.cardPositions()) expect(book.moves(p), p.key).toHaveLength(1);
    }
    for (const lesson of lessons) {
      expect(lessonItems(lesson.plans, 'de').length).toBeGreaterThan(0);
      expect(lessonLines(lesson).length).toBeGreaterThan(0);
      expect(Object.keys(lesson.title.texts).sort()).toEqual(['de', 'en']);
    }
  });

  it('reads the opening book and the popularity table', () => {
    const book = new OpeningBook(read('Openings/openings.tsv'));
    expect(book.unreadableLines).toBe(0);
    expect(book.count).toBeGreaterThan(3000);
    const match = book.match(Position.start(), ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'a2a3', 'a7a6']);
    expect(match.bookPlies).toBeGreaterThanOrEqual(6);
    expect(match.opening?.name).toContain('Italian Game');
    const popularity = new MovePopularity(read('Openings/popularity.tsv'));
    expect(popularity.positionCount).toBeGreaterThan(10_000);
    expect(popularity.moves(Position.start())[0].uci).toBe('e2e4');
    expect(popularity.share('e7e5', position('e4'))).toBeGreaterThan(0.2);
    expect(popularity.moves(position('e4 d6 d4 Nf6 Nc3 g6')).length).toBeGreaterThan(0);
  });

  it('reads chess.com archives and PGN records', () => {
    const pgn = '[Event "Live"]\n[Date "2026.12.01"]\n[White "me"]\n[Black "you"]\n[Result "0-1"]\n[TimeControl "600"]\n[Link "https://www.chess.com/game/live/123"]\n\n1. f3 e5 2. g4 Qh4# 0-1';
    const json = {
      games: [
        { url: 'u', pgn, time_control: '600', end_time: 1764590000, uuid: '11111111-2222-3333-4444-555555555555', time_class: 'rapid', rules: 'chess', white: { username: 'Me', rating: 900, result: 'checkmated' }, black: { username: 'You', rating: 950, result: 'win' } },
        { pgn, rules: 'chess960', white: {}, black: {} },
      ],
    };
    const games = gamesFromArchive(json, null);
    expect(games).toHaveLength(1);
    expect(games[0]).toMatchObject({ id: '11111111-2222-3333-4444-555555555555', white: 'Me', termination: 'checkmate', timeClass: 'rapid', result: '0-1' });
    expect(games[0].date).toBe(1764590000 * 1000);
    const records = recordsFromPGN(pgn + '\n\n' + pgn, null);
    expect(records[0].id).toBe(records[1].id);
    expect(records[0].date).toBe(Date.UTC(2026, 11, 1, 12));
    expect(timeClassOf('180+2')).toBe('blitz');
    expect(timeClassOf('1/86400')).toBe('daily');
  });
});
