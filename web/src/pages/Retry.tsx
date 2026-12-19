// Retry mistakes: positions where a mistake was played, solved again on the board.
import { useEffect, useMemo, useState } from 'preact/hooks';
import { Position } from '../core/position';
import { puzzleVerdict, type MistakePuzzle } from '../core/review';
import { engine } from '../engine/stockfish';
import { gamePuzzles, games } from '../store/games';
import { Board, type DrawShape } from '../ui/Board';
import { classColor, classSymbol, Empty, navigate } from '../ui/components';
import { san, t } from '../ui/i18n';
import { playMoveSound } from '../ui/sound';

type Feedback = 'none' | 'checking' | 'solved' | 'alternative' | 'wrong' | 'unchecked' | 'solution';

const hints: Record<string, string> = { // i18n
  pawn: 'Hint: move a pawn.',
  knight: 'Hint: move a knight.',
  bishop: 'Hint: move a bishop.',
  rook: 'Hint: move a rook.',
  queen: 'Hint: move your queen.',
  king: 'Hint: move your king.',
};

export function RetryPage({ gameID }: { gameID?: string }) {
  const puzzles = useMemo<MistakePuzzle[]>(() => {
    const source = gameID ? games.value.filter((g) => g.id === gameID) : games.value;
    return source.filter((g) => g.review).flatMap(gamePuzzles);
  }, [gameID, games.value.length]);
  const [index, setIndex] = useState(0);
  const [solved, setSolved] = useState(0);
  const [feedback, setFeedback] = useState<Feedback>('none');
  const [hint, setHint] = useState(false);
  const [played, setPlayed] = useState<{ fen: string; from: string; to: string } | null>(null);
  const [counted, setCounted] = useState(false);

  const puzzle = puzzles[index];
  const position = useMemo(() => (puzzle ? Position.fromFEN(puzzle.fen) : null), [puzzle?.id]);
  const dests = useMemo(() => position?.dests() ?? new Map(), [position]);
  useEffect(() => () => engine.stop(), []);

  if (puzzles.length === 0) {
    return (
      <div class="page">
        <Empty title={t('No mistakes to retry')} text={t('Analyzed games without mistakes – well played!')}>
          <div class="button-row">
            <button type="button" onClick={() => navigate('/games')}>{t('Games')}</button>
          </div>
        </Empty>
      </div>
    );
  }

  if (index >= puzzles.length || !puzzle || !position) {
    return (
      <div class="page">
        <Empty title={t('Solved %lld of %lld', solved, puzzles.length)} text={t('Mistakes you solve now are less likely to happen in your next game.')}>
          <div class="button-row">
            <button type="button" onClick={() => navigate(gameID ? `/game/${encodeURIComponent(gameID)}` : '/games')}>{t('Done')}</button>
            <button type="button" class="primary" onClick={() => { setIndex(0); setSolved(0); reset(); }}>{t('Start again')}</button>
          </div>
        </Empty>
      </div>
    );
  }

  function reset() {
    setFeedback('none');
    setHint(false);
    setPlayed(null);
    setCounted(false);
    engine.stop();
  }

  const finished = feedback === 'solved' || feedback === 'alternative' || feedback === 'solution';

  const move = async (uci: string) => {
    if (finished || feedback === 'checking') return;
    const step = position.play(uci);
    if (!step) return;
    playMoveSound(step.played, step.position.status);
    setPlayed({ fen: step.position.fen, from: step.played.from, to: step.played.to });
    let verdict = puzzleVerdict(puzzle, uci);
    if (!verdict) {
      const status = step.position.status;
      if (status.type === 'checkmate') verdict = { type: 'solved' };
      else if (status.type !== 'ongoing') verdict = { type: 'wrong', loss: 0.5 };
      else {
        setFeedback('checking');
        const snapshot = await engine.evaluate(step.position.fen, { depth: 14, movetime: 2000 }, 1);
        verdict = snapshot?.lines[0] ? puzzleVerdict(puzzle, uci, snapshot.lines[0].score) : null;
      }
    }
    if (!verdict) {
      setFeedback('unchecked');
      setTimeout(() => setPlayed(null), 900);
    } else if (verdict.type === 'wrong') {
      setFeedback('wrong');
      setTimeout(() => setPlayed(null), 900);
    } else {
      setFeedback(verdict.type === 'solved' ? 'solved' : 'alternative');
      if (!counted) setSolved(solved + 1);
      setCounted(true);
    }
  };

  const shapes: DrawShape[] = [];
  if (feedback === 'solution') shapes.push({ orig: puzzle.bestMove.slice(0, 2) as never, dest: puzzle.bestMove.slice(2, 4) as never, brush: 'green' });
  const bestPiece = position.pieceAt(puzzle.bestMove.slice(0, 2));
  const feedbackText: Record<Feedback, string> = {
    none: t('Your move.'),
    checking: t('Checking your move…'),
    solved: t("Correct – that's the best move!"),
    alternative: t('Correct – a strong move, about as good as the engine\'s choice.'),
    wrong: t('Not quite – try again.'),
    unchecked: t("Couldn't check this move – try again."),
    solution: t('The best move is shown on the board.'),
  };
  const tone = feedback === 'solved' || feedback === 'alternative' ? 'good' : feedback === 'wrong' || feedback === 'unchecked' ? 'bad' : 'info';

  return (
    <div class="board-page">
      <div class="board-column">
        <Board
          fen={played?.fen ?? puzzle.fen}
          orientation={puzzle.side}
          lastMove={played ? [played.from, played.to] : undefined}
          movable={finished || played ? undefined : position.sideToMove}
          dests={dests}
          onMove={move}
          shapes={shapes}
        />
      </div>
      <div class="side-panel">
        <div>
          <button type="button" class="link" onClick={() => navigate(gameID ? `/game/${encodeURIComponent(gameID)}` : '/games')}>‹ {t('Back')}</button>
          <h1 style={{ marginTop: '0.3rem' }}>{t('Retry mistakes')}</h1>
          <p class="muted">{t('Puzzle %lld of %lld', index + 1, puzzles.length)} · {t('Solved %lld of %lld', solved, puzzles.length)}</p>
        </div>
        <div class="card">
          <h2>{puzzle.side === 'white' ? t('Find a better move for White') : t('Find a better move for Black')}</h2>
          <p>
            {t('In the game:')} <strong>{san(puzzle.playedSAN)}</strong>{' '}
            <span class="class-badge" style={{ background: classColor[puzzle.classification], width: 20, height: 20, fontSize: 10 }}>
              {classSymbol[puzzle.classification]}
            </span>
          </p>
        </div>
        <div class={`feedback ${tone}`}>
          {feedback === 'checking' && <span class="spinner" style={{ display: 'inline-block', marginRight: 8, verticalAlign: 'middle' }} />}
          {feedbackText[feedback]}
          {hint && !finished && bestPiece && <p class="muted">{t(hints[bestPiece.kind])}</p>}
        </div>
        <div class="button-row wrap" style={{ marginTop: 0 }}>
          {finished ? (
            <button type="button" class="primary" onClick={() => { setIndex(index + 1); reset(); }}>
              {index + 1 < puzzles.length ? t('Next puzzle') : t('Finish')}
            </button>
          ) : (
            <>
              <button type="button" disabled={hint} onClick={() => setHint(true)}>💡 {t('Hint')}</button>
              <button type="button" onClick={() => { setFeedback('solution'); setPlayed(null); setCounted(true); }}>{t('Show solution')}</button>
              <button type="button" onClick={() => { setIndex(index + 1); reset(); }}>{t('Skip')}</button>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
