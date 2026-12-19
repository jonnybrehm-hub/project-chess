// Practice: drill the repertoire with spaced repetition (FSRS). The app plays the opponent's
// replies weighted by how often club players choose them; missed moves come back soon.
import { useEffect, useRef, useState } from 'preact/hooks';
import { isDue, Rating } from '../core/fsrs';
import { textFor } from '../core/pgn';
import { Position } from '../core/position';
import type { DrillStep } from '../core/repertoire';
import type { Side } from '../core/types';
import { cardsOf, newCardsLeftToday, openingsLoaded, planner, popularity, reviewCard } from '../store/openings';
import { settings } from '../store/settings';
import { Board, type DrawShape } from '../ui/Board';
import { Empty, navigate } from '../ui/components';
import { plural, san, t } from '../ui/i18n';
import { playMoveSound } from '../ui/sound';
import { moveLabel, openPlayOut, repertoireTitle } from './openingsShared';

type Feedback = { type: 'none' } | { type: 'newMove' } | { type: 'correct' } | { type: 'alternative'; main: string } | { type: 'wrong' };

const hints: Record<string, string> = { // i18n
  pawn: 'Hint: move a pawn.',
  knight: 'Hint: move a knight.',
  bishop: 'Hint: move a bishop.',
  rook: 'Hint: move a rook.',
  queen: 'Hint: move your queen.',
  king: 'Hint: move your king.',
};

/** Mutable practice session, mirroring PracticeView.swift. */
interface Session {
  phase: 'loading' | 'playing' | 'lineDone' | 'allDone';
  steps: DrillStep[];
  index: number;
  position: Position;
  lastMove?: [string, string];
  notes: { label: string; text: string }[];
  feedback: Feedback;
  lineCorrect: number;
  lineMissed: number;
  linesDone: number;
  missed: boolean;
  hinted: boolean;
  showArrow: boolean;
  reverting: boolean;
  freePractice: boolean;
}

export function PracticePage({ side }: { side: Side }) {
  const [, setTick] = useState(0);
  const rerender = () => setTick((n) => n + 1);
  const session = useRef<Session>({
    phase: 'loading', steps: [], index: 0, position: Position.start(), notes: [], feedback: { type: 'none' },
    lineCorrect: 0, lineMissed: 0, linesDone: 0, missed: false, hinted: false, showArrow: false, reverting: false, freePractice: false,
  });
  const timer = useRef(0);
  const s = session.current;

  useEffect(() => {
    if (openingsLoaded.value && s.phase === 'loading') nextLine();
  }, [openingsLoaded.value]);
  useEffect(() => () => clearTimeout(timer.current), []);

  function nextLine() {
    clearTimeout(timer.current);
    const line = planner(side).nextLine(newCardsLeftToday() > 0, !s.freePractice, Math.random);
    if (!line) {
      s.phase = 'allDone';
      rerender();
      return;
    }
    Object.assign(s, { steps: line, index: 0, position: Position.start(), lastMove: undefined, notes: [], lineCorrect: 0, lineMissed: 0, feedback: { type: 'none' }, phase: 'playing' });
    prepareStep();
  }

  function prepareStep() {
    s.missed = false;
    s.hinted = false;
    s.showArrow = false;
    s.reverting = false;
    const step = s.steps[s.index];
    if (!step) {
      s.phase = 'lineDone';
      s.linesDone++;
      rerender();
      return;
    }
    if (step.isOwnerMove) {
      if (step.isNew) {
        s.feedback = { type: 'newMove' };
        s.showArrow = true;
      } else if (s.feedback.type !== 'correct' && s.feedback.type !== 'alternative') {
        s.feedback = { type: 'none' };
      }
    } else {
      const expected = s.index;
      timer.current = window.setTimeout(() => {
        if (s.index === expected && s.phase === 'playing') playStep(step);
      }, expected === 0 ? 500 : 700);
    }
    rerender();
  }

  function playStep(step: DrillStep) {
    const result = s.position.play(step.uci);
    if (!result) return;
    playMoveSound(result.played, result.position.status);
    const text = textFor(step.note, settings.value.language);
    if (text) s.notes.push({ label: moveLabel(step.san, step.position), text });
    else if (!step.isOwnerMove) {
      const share = popularity.value?.share(step.uci, step.position);
      if (share !== undefined) s.notes.push({ label: moveLabel(step.san, step.position), text: `${Math.round(share * 100)} %` });
    }
    s.position = result.position;
    s.lastMove = [result.played.from, result.played.to];
    s.index++;
    prepareStep();
  }

  function attempt(uci: string) {
    const step = s.steps[s.index];
    if (!step || !step.isOwnerMove || s.reverting || s.phase !== 'playing') return;
    if (step.accepted.includes(uci)) {
      if (!s.missed) {
        rateCorrect(step);
        s.lineCorrect++;
        s.feedback = uci === step.uci ? { type: 'correct' } : { type: 'alternative', main: san(step.san) };
      } else {
        s.feedback = { type: 'none' };
      }
      playStep(step);
      return;
    }
    // Wrong: show the move, take it back and show the repertoire move.
    if (!s.missed) {
      s.missed = true;
      s.lineMissed++;
      reviewCard(step.cardKey, side, Rating.again);
    }
    s.feedback = { type: 'wrong' };
    const shown = s.position.play(uci);
    if (!shown) return;
    playMoveSound(shown.played, shown.position.status);
    const before = s.position;
    const previousMove = s.lastMove;
    s.position = shown.position;
    s.lastMove = [shown.played.from, shown.played.to];
    s.reverting = true;
    const expected = s.index;
    rerender();
    timer.current = window.setTimeout(() => {
      if (s.index !== expected) return;
      s.position = before;
      s.lastMove = previousMove;
      s.reverting = false;
      s.showArrow = true;
      rerender();
    }, 800);
  }

  function rateCorrect(step: DrillStep) {
    const card = cardsOf(side)[step.cardKey];
    if (!card) {
      // A new move, played with the arrow: it comes back tomorrow.
      reviewCard(step.cardKey, side, Rating.hard);
      return;
    }
    if (s.freePractice || !isDue(card, Date.now())) return;
    reviewCard(step.cardKey, side, s.hinted ? Rating.hard : Rating.good);
  }

  const counts = planner(side).counts();
  const header = (
    <div>
      <button type="button" class="link" onClick={() => navigate('/openings')}>‹ {t('Openings')}</button>
      <div class="panel-header" style={{ marginTop: '0.3rem' }}>
        <h1>{repertoireTitle(side)}</h1>
        <div>
          {counts.due > 0 && <span class="chip due">{t('%lld due', counts.due)}</span>}{' '}
          {counts.new > 0 && <span class="chip new">{t('%lld new', counts.new)}</span>}
        </div>
      </div>
      {s.freePractice && <p class="muted small">{t('Free practice')}</p>}
    </div>
  );

  if (s.phase === 'loading') return <div class="page muted">{t('Loading…')}</div>;
  if (s.phase === 'allDone') {
    return (
      <div class="page">
        {header}
        <Empty title={`✅ ${t('All done for now')}`}>
          {s.linesDone > 0 && <p>{plural(s.linesDone, 'You practised 1 line.', 'You practised %lld lines.')}</p>}
          <p>
            {counts.new > 0 && newCardsLeftToday() === 0
              ? t("You have learned today's new moves. More come tomorrow.")
              : t('No moves are due. Come back tomorrow – short daily practice works best.')}
          </p>
          <div class="button-row">
            <button type="button" onClick={() => { s.freePractice = true; nextLine(); }}>↻ {t('Practise anyway')}</button>
          </div>
        </Empty>
      </div>
    );
  }

  const step = s.steps[s.index];
  const ownerTurn = s.phase === 'playing' && step?.isOwnerMove && !s.reverting;
  const shapes: DrawShape[] = ownerTurn && s.showArrow ? [{ orig: step.uci.slice(0, 2) as never, dest: step.uci.slice(2, 4) as never, brush: 'green' }] : [];
  const hintPiece = ownerTurn && s.hinted ? s.position.pieceAt(step.uci.slice(0, 2)) : undefined;
  const f = s.feedback;
  const feedbackText =
    f.type === 'newMove' ? t('New move: play the move the arrow shows.')
      : f.type === 'correct' ? t('Correct!')
        : f.type === 'alternative' ? t('Also in your repertoire. The main move here is %@.', f.main)
          : f.type === 'wrong' ? t('Not your repertoire move – play the move the arrow shows.')
            : ownerTurn ? t('Your move.') : '…';
  const tone = f.type === 'correct' || f.type === 'alternative' ? 'good' : f.type === 'wrong' ? 'bad' : f.type === 'newMove' ? 'info' : 'info';

  return (
    <div class="board-page">
      <div class="board-column">
        <Board
          fen={s.position.fen}
          orientation={side}
          lastMove={s.lastMove}
          movable={ownerTurn ? side : undefined}
          dests={ownerTurn ? s.position.dests() : undefined}
          onMove={attempt}
          shapes={shapes}
        />
      </div>
      <div class="side-panel">
        {header}
        {s.phase === 'playing' ? (
          <div class={`feedback ${tone}`}>
            {feedbackText}
            {hintPiece && <p class="muted">{t(hints[hintPiece.kind])}</p>}
          </div>
        ) : (
          <div class="feedback good">
            ✓ {t('Line complete.')} <span class="muted">{t('%lld correct, %lld missed', s.lineCorrect, s.lineMissed)}</span>
          </div>
        )}
        {s.notes.slice(-2).map((note, i) => (
          <div class="note" key={`${s.index}-${i}`}>
            <span class="who">{note.label}</span>
            {note.text}
          </div>
        ))}
        <div class="button-row wrap" style={{ marginTop: 0 }}>
          {s.phase === 'playing' && ownerTurn && !s.showArrow && (
            <button type="button" disabled={s.hinted} onClick={() => { s.hinted = true; rerender(); }}>💡 {t('Hint')}</button>
          )}
          {s.phase === 'lineDone' && (
            <>
              <button type="button" class="primary" onClick={nextLine}>{t('Next line')} ›</button>
              <button type="button" onClick={() => openPlayOut(s.steps.map((x) => x.uci), side)}>♞ {t('Play on')}</button>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
