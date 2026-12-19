// Game list: chess.com import, PGN paste, filters, analysis queue.
import { useMemo, useState } from 'preact/hooks';
import { openingFamily, winnerOf, type TimeClass } from '../core/games';
import { analyzer } from '../engine/analyzer';
import {
  deleteGame,
  gamePuzzles,
  gameReport,
  games,
  gamesLoaded,
  importChessCom,
  importPGN,
  importStatus,
  userSide,
  type ImportError,
  type StoredGame,
} from '../store/games';
import { settings, updateSettings } from '../store/settings';
import { Dialog, Empty, formatDate, navigate } from '../ui/components';
import { plural, t } from '../ui/i18n';

const timeClassTitles: Record<TimeClass, string> = { // i18n
  bullet: 'Bullet',
  blitz: 'Blitz',
  rapid: 'Rapid',
  daily: 'Daily',
  unknown: 'Other',
};

export const timeClassTitle = (c: TimeClass) => t(timeClassTitles[c]);

const importErrorText: Record<ImportError, string> = { // i18n
  invalidUsername: 'That is not a valid chess.com username.',
  userNotFound: "chess.com doesn't know this username.",
  rateLimited: 'chess.com is busy. Try again in a minute.',
  network: "Couldn't reach chess.com. Check your internet connection.",
  noGamesInPGN: 'No games found in the text.',
};

/** Queues the newest new games for analysis if automatic analysis is on. */
export function autoAnalyze(ids: string[]) {
  if (settings.value.autoAnalyze && ids.length > 0) analyzer.enqueue(ids.slice(0, 10));
}

type ResultFilter = 'all' | 'win' | 'loss' | 'draw';

export function outcome(game: StoredGame): 'win' | 'loss' | 'draw' | null {
  const side = userSide(game);
  const winner = winnerOf(game.result);
  if (game.result === '1/2-1/2') return 'draw';
  if (!side || !winner) return null;
  return winner === side ? 'win' : 'loss';
}

export function GamesPage() {
  const username = settings.value.chessComUsername;
  const [showPaste, setShowPaste] = useState(false);
  const [query, setQuery] = useState('');
  const [result, setResult] = useState<ResultFilter>('all');
  const [color, setColor] = useState<'all' | 'white' | 'black'>('all');
  const [timeClass, setTimeClass] = useState<TimeClass | 'all'>('all');
  const list = games.value;
  const status = importStatus.value;
  const running = status.state === 'running';

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return list.filter((g) => {
      const side = userSide(g);
      if (color !== 'all' && side !== color) return false;
      if (timeClass !== 'all' && g.timeClass !== timeClass) return false;
      if (result !== 'all' && outcome(g) !== result) return false;
      if (!q) return true;
      const opponent = side === 'white' ? g.black : side === 'black' ? g.white : `${g.white} ${g.black}`;
      return opponent.toLowerCase().includes(q) || (g.opening?.name.toLowerCase().includes(q) ?? false);
    });
  }, [list, query, result, color, timeClass, username]);

  const analyzed = list.filter((g) => g.review);
  const mistakes = analyzed.reduce((sum, g) => sum + gamePuzzles(g).length, 0);
  const unanalyzed = list.filter((g) => !g.review && !analyzer.isQueued(g.id)).map((g) => g.id);

  const refresh = async (older: boolean) => autoAnalyze(await importChessCom(settings.value.chessComUsername, older));

  if (!gamesLoaded.value) return <div class="page muted">{t('Loading games…')}</div>;

  return (
    <div class="page">
      <div class="page-header">
        <h1>{t('Games')}</h1>
        <div class="button-row wrap" style={{ marginTop: 0 }}>
          {username && (
            <button type="button" disabled={running} onClick={() => refresh(false)}>
              ⟳ {t('Refresh')}
            </button>
          )}
          {username && list.length > 0 && (
            <button type="button" disabled={running} onClick={() => refresh(true)}>
              {t('Load older games')}
            </button>
          )}
          <button type="button" onClick={() => setShowPaste(true)}>{t('Paste PGN')}</button>
          {unanalyzed.length > 0 && (
            <button type="button" onClick={() => analyzer.enqueue(unanalyzed)}>{t('Analyze all games')}</button>
          )}
        </div>
      </div>

      <ImportStatusLine />

      {!username && list.length === 0 ? (
        <ImportCard />
      ) : list.length === 0 ? (
        <Empty title={t('No games found in the last three months.')}>
          <div class="button-row">
            <button type="button" class="primary" disabled={running} onClick={() => refresh(true)}>{t('Load older games')}</button>
          </div>
        </Empty>
      ) : (
        <>
          {mistakes > 0 && (
            <div class="card row clickable" onClick={() => navigate('/retry')}>
              <span style={{ fontSize: '1.4rem' }}>🎯</span>
              <div class="grow">
                <div class="title">{t('Retry my mistakes')}</div>
                <div class="subtitle">
                  {plural(mistakes, '1 mistake', '%lld mistakes')} · {plural(analyzed.length, '1 analyzed game', '%lld analyzed games')}
                </div>
              </div>
              <span class="muted">›</span>
            </div>
          )}
          <div class="filters">
            <input class="text-input" placeholder={t('Opponent or opening')} value={query} onInput={(e) => setQuery(e.currentTarget.value)} />
            <select value={result} onChange={(e) => setResult(e.currentTarget.value as ResultFilter)} title={t('Result')}>
              <option value="all">{t('Result')}: {t('All')}</option>
              <option value="win">{t('Wins')}</option>
              <option value="loss">{t('Losses')}</option>
              <option value="draw">{t('Draws')}</option>
            </select>
            <select value={color} onChange={(e) => setColor(e.currentTarget.value as 'all')} title={t('Color')}>
              <option value="all">{t('Color')}: {t('All')}</option>
              <option value="white">{t('White')}</option>
              <option value="black">{t('Black')}</option>
            </select>
            <select value={timeClass} onChange={(e) => setTimeClass(e.currentTarget.value as TimeClass)} title={t('Time control')}>
              <option value="all">{t('Time control')}: {t('All')}</option>
              {(['bullet', 'blitz', 'rapid', 'daily', 'unknown'] as TimeClass[]).map((c) => (
                <option value={c} key={c}>{timeClassTitle(c)}</option>
              ))}
            </select>
          </div>
          <div class="card">
            <p class="muted small">{plural(filtered.length, '1 game', '%lld games')}</p>
            {filtered.map((game) => (
              <GameRow game={game} key={game.id} />
            ))}
          </div>
        </>
      )}
      {showPaste && <PasteGamesDialog onClose={() => setShowPaste(false)} />}
    </div>
  );
}

function GameRow({ game }: { game: StoredGame }) {
  const side = userSide(game);
  const result = outcome(game);
  const report = gameReport(game);
  const queuePosition = analyzer.queue.value.indexOf(game.id);
  const opponent = side === 'white' ? `${game.black}` : side === 'black' ? `${game.white}` : `${game.white} – ${game.black}`;
  const opponentElo = side === 'white' ? game.blackElo : side === 'black' ? game.whiteElo : undefined;
  const accuracy = report && (side ? (side === 'white' ? report.accuracyWhite : report.accuracyBlack) : report.accuracyWhite);
  return (
    <div class="row clickable" onClick={() => navigate(`/game/${encodeURIComponent(game.id)}`)}>
      <span class={result === 'win' ? 'result-win' : result === 'loss' ? 'result-loss' : 'result-draw'} style={{ width: '1.6rem', textAlign: 'center' }}>
        {result === 'win' ? '+' : result === 'loss' ? '−' : result === 'draw' ? '½' : game.result === '1-0' ? '1-0' : game.result === '0-1' ? '0-1' : '·'}
      </span>
      <span title={side ? t(side === 'white' ? 'White' : 'Black') : ''}>{side === 'white' ? '⚪' : side === 'black' ? '⚫' : ''}</span>
      <div class="grow">
        <div class="title">
          {opponent}
          {opponentElo ? <span class="muted"> ({opponentElo})</span> : null}
        </div>
        <div class="subtitle">
          {timeClassTitle(game.timeClass)} · {formatDate(game.date)}
          {game.opening ? ` · ${openingFamily(game.opening)}` : ''}
        </div>
      </div>
      {accuracy !== undefined && accuracy !== null ? (
        <span class="chip ok" title={t('Accuracy')}>{accuracy.toFixed(1)} %</span>
      ) : queuePosition === 0 ? (
        <span class="chip">
          <span class="spinner" style={{ display: 'inline-block', width: 10, height: 10, verticalAlign: 'middle', marginRight: 4 }} />
          {Math.round(analyzer.progress.value * 100)} %
        </span>
      ) : queuePosition > 0 ? (
        <span class="chip">{t('Waiting for analysis')}</span>
      ) : (
        <button
          type="button"
          onClick={(e) => {
            e.stopPropagation();
            analyzer.enqueue([game.id]);
          }}
        >
          {t('Analyze')}
        </button>
      )}
      <button
        type="button"
        class="icon-button"
        title={t('Delete')}
        onClick={(e) => {
          e.stopPropagation();
          if (confirm(t('Delete this game?'))) {
            analyzer.remove(game.id);
            void deleteGame(game.id);
          }
        }}
      >
        🗑
      </button>
    </div>
  );
}

function ImportStatusLine() {
  const status = importStatus.value;
  if (status.state === 'idle') return null;
  return (
    <div class="card row" style={{ marginBottom: '1rem' }}>
      {status.state === 'running' && <span class="spinner" />}
      <span class={`grow ${status.state === 'failed' ? 'warning' : ''}`}>
        {status.state === 'running'
          ? t('Loading games…')
          : status.state === 'finished'
            ? status.added === 0
              ? t('No new games')
              : plural(status.added, '1 new game', '%lld new games')
            : t(importErrorText[status.error])}
      </span>
      {status.state !== 'running' && (
        <button type="button" class="icon-button" title={t('Close')} onClick={() => (importStatus.value = { state: 'idle' })}>✕</button>
      )}
    </div>
  );
}

function ImportCard() {
  const [name, setName] = useState(settings.value.chessComUsername);
  const running = importStatus.value.state === 'running';
  const start = async () => {
    updateSettings({ chessComUsername: name.trim() });
    autoAnalyze(await importChessCom(name, false));
  };
  return (
    <div class="card" style={{ maxWidth: 520 }}>
      <h2>{t('Import your games')}</h2>
      <p class="muted">{t('Enter your chess.com username. Your games are loaded from the public chess.com API and stay in this browser.')}</p>
      <div class="button-row">
        <input class="text-input" placeholder={t('chess.com username')} value={name} onInput={(e) => setName(e.currentTarget.value)} onKeyDown={(e) => e.key === 'Enter' && start()} />
        <button type="button" class="primary" disabled={running || !name.trim()} onClick={start}>{t('Import games')}</button>
      </div>
    </div>
  );
}

export function PasteGamesDialog({ onClose }: { onClose: () => void }) {
  const [text, setText] = useState('');
  const load = async () => {
    const added = await importPGN(text);
    if (importStatus.value.state === 'finished') {
      autoAnalyze(added);
      onClose();
    }
  };
  const status = importStatus.value;
  return (
    <Dialog title={t('Paste PGN')} onClose={onClose} wide>
      <textarea class="text-area" placeholder={t('Paste one or more games in PGN format.')} value={text} onInput={(e) => setText(e.currentTarget.value)} autoFocus />
      {status.state === 'failed' && status.error === 'noGamesInPGN' && <p class="warning">{t('No games found in the text.')}</p>}
      <div class="button-row end">
        <button type="button" onClick={onClose}>{t('Cancel')}</button>
        <button type="button" class="primary" disabled={!text.trim()} onClick={load}>{t('Import')}</button>
      </div>
    </Dialog>
  );
}
