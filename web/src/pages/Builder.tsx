// Repertoire builder: play moves to add them, see club popularity, edit, import, move tree.
import { useMemo, useState } from 'preact/hooks';
import { isTextEmpty } from '../core/pgn';
import { Position } from '../core/position';
import type { RepertoireBook } from '../core/repertoire';
import type { Side } from '../core/types';
import { bookOf, clearSide, popularity, setBook } from '../store/openings';
import { Board, type DrawShape } from '../ui/Board';
import { Dialog, navigate, Section, toast } from '../ui/components';
import { lang, local, plural, san, t } from '../ui/i18n';
import { playMoveSound } from '../ui/sound';
import { builderRequest, ImportRepertoireDialog, lineText, moveLabel, openBuilder, repertoireTitle, SidePicker } from './openingsShared';

export function BuilderPage({ side }: { side: Side }) {
  const request = builderRequest.value;
  const [path, setPath] = useState<string[]>(request?.side === side ? request.moves : []);
  const [dialog, setDialog] = useState<'import' | 'tree' | null>(null);
  const book = bookOf(side);
  const steps = useMemo(() => {
    const list: { position: Position; uci: string; san: string }[] = [];
    let position = Position.start();
    for (const uci of path) {
      const result = position.play(uci);
      if (!result) break;
      list.push({ position, uci, san: result.played.san });
      position = result.position;
    }
    return { list, position };
  }, [path]);
  const position = steps.position;
  const moves = book.moves(position);
  const ownerTurn = position.sideToMove === side;
  const newMoves = steps.list.filter((s) => !book.contains(s.uci, s.position)).length;
  const popular = popularity.value?.moves(position) ?? [];
  const total = popularity.value?.total(position) ?? 0;
  const share = (uci: string) => (total > 0 ? (popular.find((e) => e.uci === uci)?.count ?? 0) / total : undefined);
  const missingPopular = popular.filter((e) => e.count / total >= 0.02 && !moves.some((m) => m.uci === e.uci)).slice(0, 6);

  const play = (uci: string) => {
    const result = position.play(uci);
    if (!result) return;
    playMoveSound(result.played);
    setPath([...steps.list.map((s) => s.uci), uci]);
  };

  const addPath = () => {
    let next: RepertoireBook = book;
    for (const step of steps.list) next = next.add(step.uci, step.position) ?? next;
    setBook(side, next);
    toast(plural(newMoves, 'Added 1 new move.', 'Added %lld new moves.'));
  };

  const addMove = (uci: string) => {
    const next = book.add(uci, position);
    if (next) setBook(side, next);
  };

  const shapes: DrawShape[] = moves.map((m, i) => ({
    orig: m.uci.slice(0, 2) as never,
    dest: m.uci.slice(2, 4) as never,
    brush: i === 0 ? 'green' : 'paleGreen',
  }));
  const last = steps.list[steps.list.length - 1];
  const lastMove = last ? ([last.uci.slice(0, 2), last.uci.slice(2, 4)] as [string, string]) : undefined;

  return (
    <div class="board-page">
      <div class="board-column">
        <Board fen={position.fen} orientation={side} lastMove={lastMove} movable={position.sideToMove} dests={position.dests()} onMove={play} shapes={shapes} />
        <div class="nav-buttons">
          <button type="button" title={t('Start position')} disabled={path.length === 0} onClick={() => setPath([])}>⏮</button>
          <button type="button" title={t('Back')} disabled={path.length === 0} onClick={() => setPath(path.slice(0, -1))}>◀</button>
          <button type="button" title={t('Forward')} disabled={moves.length === 0} onClick={() => play(moves[0].uci)}>▶</button>
        </div>
      </div>
      <div class="side-panel">
        <div>
          <button type="button" class="link" onClick={() => navigate('/openings')}>‹ {t('Openings')}</button>
          <div class="panel-header" style={{ marginTop: '0.3rem' }}>
            <h1>{repertoireTitle(side)}</h1>
            <SidePicker side={side} onChange={(s) => openBuilder(s)} />
          </div>
          <p class="muted small">{steps.list.length > 0 ? lineText(steps.list.map((s) => s.san)) : t('Start position')}</p>
        </div>

        {newMoves > 0 && (
          <button type="button" class="primary" onClick={addPath}>
            ＋ {t('Add this line to my repertoire')} ({plural(newMoves, '1 new move', '%lld new moves')})
          </button>
        )}

        <Section title={ownerTurn ? t('Your move here') : t('Replies you have prepared for')}>
          {moves.length === 0 && <p class="muted">{t('No repertoire moves here yet. Play a move on the board, then add it.')}</p>}
          {moves.map((m, i) => {
            const p = share(m.uci);
            return (
              <div class="row" key={m.uci}>
                <button type="button" class="link" onClick={() => play(m.uci)}>
                  <strong>{moveLabel(m.san, position)}</strong>
                </button>
                {ownerTurn && i === 0 && moves.length > 1 && <span class="chip ok">{t('main move')}</span>}
                <div class="grow subtitle">{!isTextEmpty(m.note) ? local(m.note) : ''}</div>
                {p !== undefined && <span class="muted small">{Math.round(p * 100)} %</span>}
                {ownerTurn && i > 0 && (
                  <button type="button" class="icon-button" title={t('Make main move')} onClick={() => setBook(side, book.makeMain(m.uci, position))}>⬆</button>
                )}
                <button
                  type="button"
                  class="icon-button"
                  title={t('Delete')}
                  onClick={() => confirm(t('Delete %@ and every move after it?', san(m.san))) && setBook(side, book.remove(m.uci, position))}
                >
                  🗑
                </button>
              </div>
            );
          })}
        </Section>

        <Section
          title={t('Popular with club players')}
          footer={!popularity.value ? t('Move statistics are not available.') : total > 0 ? t('From %lld lichess games, players rated 1500–1900 (about 1200–1600 on chess.com).', total.toLocaleString(lang() === 'de' ? 'de-DE' : 'en-GB')) : t('Not enough club games reach this position.')}
        >
          {popularity.value && total > 0 && missingPopular.length === 0 && <p class="muted">{t('All common moves are in your repertoire.')}</p>}
          {missingPopular.map((entry) => {
            const result = position.play(entry.uci);
            if (!result) return null;
            return (
              <div class="row" key={entry.uci}>
                <button type="button" class="link" onClick={() => play(entry.uci)}>
                  <strong>{moveLabel(result.played.san, position)}</strong>
                </button>
                <div class="grow" />
                <span class="muted small">{Math.round((entry.count / total) * 100)} %</span>
                <button type="button" onClick={() => addMove(entry.uci)}>＋ {t('Add')}</button>
              </div>
            );
          })}
        </Section>

        <div class="button-row wrap" style={{ marginTop: 0 }}>
          <button type="button" onClick={() => setDialog('import')}>{t('Import PGN')}</button>
          <button type="button" onClick={() => setDialog('tree')} disabled={book.isEmpty}>🌳 {t('Move tree')}</button>
          <button
            type="button"
            class="danger"
            disabled={book.isEmpty}
            onClick={() => {
              if (confirm(t('Delete the whole repertoire for this side, including practice progress?'))) {
                clearSide(side);
                setPath([]);
              }
            }}
          >
            {t('Delete repertoire')}
          </button>
        </div>
      </div>
      {dialog === 'import' && <ImportRepertoireDialog side={side} onClose={() => setDialog(null)} />}
      {dialog === 'tree' && (
        <Dialog title={t('Move tree')} onClose={() => setDialog(null)} wide>
          <MoveTree book={book} onSelect={(moves) => { setPath(moves); setDialog(null); }} />
        </Dialog>
      )}
    </div>
  );
}

/** The repertoire as a tree: one segment per branch; positions reached twice are marked. */
function MoveTree({ book, onSelect }: { book: RepertoireBook; onSelect: (moves: string[]) => void }) {
  const seen = new Set<string>();
  const render = (position: Position, moves: string[], sans: string[], depth: number): preact.JSX.Element[] => {
    const list = book.moves(position);
    if (depth > 60) return [];
    if (seen.has(position.key) && moves.length > 0) {
      return [<div class="segment transposes" key={`${moves.join()}-t`}>↪ {t('transposes to another line')}</div>];
    }
    seen.add(position.key);
    return list.map((m) => {
      // Follow single continuations into one segment.
      let p = position.playing(m.uci)!;
      const segmentMoves = [...moves, m.uci];
      const segmentSans = [...sans, m.san];
      let next = book.moves(p);
      while (next.length === 1 && !seen.has(p.key)) {
        seen.add(p.key);
        segmentMoves.push(next[0].uci);
        segmentSans.push(next[0].san);
        p = p.playing(next[0].uci)!;
        next = book.moves(p);
      }
      const text = segmentSans
        .map((s, i) => ({ s, i }))
        .slice(sans.length)
        .map(({ s, i }) => (i % 2 === 0 ? `${i / 2 + 1}. ${san(s)}` : i === sans.length ? `${Math.floor(i / 2) + 1}… ${san(s)}` : san(s)))
        .join(' ');
      return (
        <div key={segmentMoves.join()}>
          <div class="segment">
            <button type="button" class="link" onClick={() => onSelect(segmentMoves)}>{text}</button>
          </div>
          {next.length > 0 && <div class="branch">{render(p, segmentMoves, segmentSans, depth + 1)}</div>}
        </div>
      );
    });
  };
  return <div class="tree">{render(Position.start(), [], [], 0)}</div>;
}
