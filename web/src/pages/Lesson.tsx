// Learn mode: walk through a lesson line by line; the arrow shows your move, the opponent's
// replies play themselves, and every move is explained.
import { useEffect, useMemo, useRef, useState } from 'preact/hooks';
import { lessonLines } from '../core/lesson';
import { isTextEmpty, textFromComments, type PGNMoveNode } from '../core/pgn';
import { Position } from '../core/position';
import { addLesson, containsLesson, lessons, openingsLoaded } from '../store/openings';
import { Board, type DrawShape } from '../ui/Board';
import { Dialog, Empty, navigate, toast } from '../ui/components';
import { local, plural, t } from '../ui/i18n';
import { playMoveSound } from '../ui/sound';
import { LessonIdeas, moveLabel, openPlayOut } from './openingsShared';

interface Note {
  label: string;
  text: string;
}

export function LessonPage({ id }: { id: string }) {
  const lesson = lessons.value.find((l) => l.id === id);
  const lines = useMemo(() => (lesson ? lessonLines(lesson) : []), [lesson]);
  const [phase, setPhase] = useState<'intro' | 'playing' | 'lineDone' | 'done'>('intro');
  const [lineIndex, setLineIndex] = useState(0);
  const [step, setStep] = useState(0);
  const [notes, setNotes] = useState<Note[]>([]);
  const [wrong, setWrong] = useState(false);
  const [showIdeas, setShowIdeas] = useState(false);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);

  const line: PGNMoveNode[] = lines[lineIndex] ?? [];
  const positions = useMemo(() => {
    const list = [Position.start()];
    for (const node of line) list.push(list[list.length - 1].playing(node.uci)!);
    return list;
  }, [line]);

  // Opponent moves play themselves.
  useEffect(() => {
    clearTimeout(timer.current);
    if (phase !== 'playing' || !lesson) return;
    if (step >= line.length) {
      setPhase(lineIndex + 1 >= lines.length ? 'done' : 'lineDone');
      return;
    }
    if (positions[step].sideToMove !== lesson.side) {
      timer.current = window.setTimeout(() => advance(), step === 0 ? 500 : 800);
    }
  }, [phase, step, lineIndex]);

  if (!lesson) return <div class="page">{openingsLoaded.value ? <Empty title={t('Lesson not found')} /> : <p class="muted">{t('Loading…')}</p>}</div>;

  function advance() {
    const node = line[step];
    const position = positions[step];
    const result = position.play(node.uci);
    if (!result) return;
    playMoveSound(result.played, result.position.status);
    const text = textFromComments(node.comments);
    if (!isTextEmpty(text)) setNotes((list) => [...list, { label: moveLabel(node.san, position), text: local(text) }]);
    setWrong(false);
    setStep(step + 1);
  }

  function start(index: number, skipShared: boolean) {
    clearTimeout(timer.current);
    let shared = 0;
    if (skipShared && index > 0) {
      const previous = lines[index - 1];
      const next = lines[index];
      while (shared < previous.length && shared < next.length && previous[shared] === next[shared]) shared++;
    }
    setLineIndex(index);
    setStep(shared);
    setNotes([]);
    setWrong(false);
    setPhase('playing');
  }

  const position = positions[Math.min(step, positions.length - 1)];
  const node = line[step];
  const ownerTurn = phase === 'playing' && node !== undefined && position.sideToMove === lesson.side;
  const last = step > 0 ? positions[step - 1].play(line[step - 1].uci)?.played : undefined;
  const shapes: DrawShape[] = ownerTurn ? [{ orig: node.uci.slice(0, 2) as never, dest: node.uci.slice(2, 4) as never, brush: 'green' }] : [];

  const onMove = (uci: string) => {
    if (!ownerTurn) return;
    if (uci === node.uci) advance();
    else setWrong(true);
  };

  const inRepertoire = containsLesson(lesson);

  if (phase === 'intro') {
    return (
      <div class="page">
        <button type="button" class="link" onClick={() => navigate('/openings')}>‹ {t('Openings')}</button>
        <h1 style={{ margin: '0.4rem 0' }}>{local(lesson.title)}</h1>
        <p class="muted">
          {lesson.side === 'white' ? t('You play White') : t('You play Black')} · {plural(lines.length, '1 line', '%lld lines')}
        </p>
        <div class="card">
          <p>{local(lesson.intro)}</p>
          <div class="button-row wrap">
            <button type="button" class="primary" onClick={() => start(0, false)}>▶ {t('Start lesson')}</button>
            {inRepertoire ? (
              <span class="chip ok">✓ {t('In your repertoire – it comes up in Practice.')}</span>
            ) : (
              <button type="button" onClick={() => { const added = addLesson(lesson); toast(plural(added, 'Added 1 new move.', 'Added %lld new moves.')); }}>
                ＋ {t('Add to my repertoire')}
              </button>
            )}
          </div>
        </div>
        <LessonIdeas lesson={lesson} />
      </div>
    );
  }

  return (
    <div class="board-page">
      <div class="board-column">
        <Board
          fen={position.fen}
          orientation={lesson.side}
          lastMove={last ? [last.from, last.to] : undefined}
          movable={ownerTurn ? lesson.side : undefined}
          dests={ownerTurn ? position.dests() : undefined}
          onMove={onMove}
          shapes={shapes}
        />
      </div>
      <div class="side-panel">
        <div>
          <button type="button" class="link" onClick={() => setPhase('intro')}>‹ {local(lesson.title)}</button>
          <p class="muted" style={{ marginTop: '0.3rem' }}>{t('Line %lld of %lld', lineIndex + 1, lines.length)}</p>
        </div>
        {phase === 'playing' && (
          <div class={`feedback ${wrong ? 'bad' : 'info'}`}>
            {wrong ? t('Not this move – follow the green arrow.') : ownerTurn ? t('Your move: play the move the arrow shows.') : '…'}
          </div>
        )}
        {phase === 'lineDone' && <div class="feedback good">✓ {t('Line complete.')}</div>}
        {phase === 'done' && <div class="feedback good">🎉 {t('Lesson complete – well done!')}</div>}
        {notes.slice(-2).map((note, i) => (
          <div class="note" key={`${lineIndex}-${notes.length}-${i}`}>
            <span class="who">{note.label}</span>
            {note.text}
          </div>
        ))}
        <div class="button-row wrap" style={{ marginTop: 0 }}>
          {phase === 'playing' && (
            <>
              <button type="button" onClick={() => start(lineIndex, false)}>↺ {t('Restart line')}</button>
              {lineIndex + 1 < lines.length && <button type="button" onClick={() => start(lineIndex + 1, true)}>{t('Skip line')}</button>}
            </>
          )}
          {(phase === 'lineDone' || phase === 'done') && (
            <>
              {phase === 'lineDone' ? (
                <button type="button" class="primary" onClick={() => start(lineIndex + 1, true)}>{t('Next line')} ›</button>
              ) : (
                <button type="button" class="primary" onClick={() => navigate('/openings')}>{t('Finish')}</button>
              )}
              <button type="button" onClick={() => openPlayOut(line.map((n) => n.uci), lesson.side)}>♞ {t('Play on')}</button>
              {phase === 'done' && <button type="button" onClick={() => start(0, false)}>{t('Start again')}</button>}
            </>
          )}
          <button type="button" onClick={() => setShowIdeas(true)}>💡 {t('Key ideas')}</button>
        </div>
      </div>
      {showIdeas && (
        <Dialog title={t('Key ideas')} onClose={() => setShowIdeas(false)} wide>
          <LessonIdeas lesson={lesson} />
        </Dialog>
      )}
    </div>
  );
}
