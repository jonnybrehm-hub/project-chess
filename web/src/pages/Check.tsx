// Repertoire check: where your recent chess.com games left your repertoire.
import { useMemo, useState } from 'preact/hooks';
import { checkRepertoire, type RepertoireDeviation } from '../core/repertoire';
import type { Position } from '../core/position';
import type { Side } from '../core/types';
import { games, userSide, type StoredGame } from '../store/games';
import { bookOf, hasRepertoire, practiseSoon } from '../store/openings';
import { settings } from '../store/settings';
import { Empty, formatDate, navigate, Section, toast } from '../ui/components';
import { plural, san, t } from '../ui/i18n';
import { openBuilder } from './openingsShared';

interface Item {
  game: StoredGame;
  side: Side;
  deviation: RepertoireDeviation;
  position: Position;
}

export function CheckPage() {
  const [practised, setPractised] = useState<Set<string>>(new Set());
  const items = useMemo<Item[]>(() => {
    return games.value
      .filter((g) => !g.startFEN && userSide(g))
      .slice(0, 60)
      .map((game) => {
        const side = userSide(game)!;
        const { deviation, position } = checkRepertoire(bookOf(side), game.moves);
        return { game, side, deviation, position };
      });
  }, [games.value, settings.value.chessComUsername]);

  const back = <button type="button" class="link" onClick={() => navigate('/openings')}>‹ {t('Openings')}</button>;
  if (!settings.value.chessComUsername) {
    return <div class="page">{back}<Empty title={t('No chess.com username')} text={t('Enter your chess.com username in Settings and import your games first.')} /></div>;
  }
  if (!hasRepertoire()) {
    return <div class="page">{back}<Empty title={t('No repertoire yet')} text={t('Set up your repertoire in the Openings tab first.')} /></div>;
  }
  if (items.length === 0) {
    return <div class="page">{back}<Empty title={t('No games to check')} text={t('Import your chess.com games in the Games tab.')} /></div>;
  }

  const ownerLeft = items.filter((i) => i.deviation.type === 'ownerLeft').length;
  const opponentLeft = items.filter((i) => i.deviation.type === 'opponentLeft').length;
  const followed = items.length - ownerLeft - opponentLeft;

  return (
    <div class="page">
      {back}
      <h1 style={{ margin: '0.4rem 0 1rem' }}>{t('Repertoire check')}</h1>
      <div class="stat-grid" style={{ marginBottom: '0.6rem' }}>
        <div class="stat"><div class="value danger">{ownerLeft}</div><div class="label">{t('You left it')}</div></div>
        <div class="stat"><div class="value warning">{opponentLeft}</div><div class="label">{t('Opponent left it')}</div></div>
        <div class="stat"><div class="value good">{followed}</div><div class="label">{t('Stayed in it')}</div></div>
      </div>
      <p class="muted small" style={{ marginBottom: '1rem' }}>{plural(items.length, 'Based on your last game.', 'Based on your last %lld games.')}</p>
      <Section title={t('Recent games')}>
        {items.map(({ game, side, deviation, position }) => {
          const opponent = side === 'white' ? game.black : game.white;
          let text: string;
          let action: preact.JSX.Element | null = null;
          if (deviation.type === 'ownerLeft') {
            text = t('You left your repertoire with %@. Your repertoire move: %@.', san(deviation.played), deviation.expected.map(san).join(', '));
            action = practised.has(game.id) ? (
              <span class="chip ok">✓</span>
            ) : (
              <button
                type="button"
                onClick={() => {
                  practiseSoon(position.key, side);
                  setPractised(new Set([...practised, game.id]));
                  toast(t('Added to practice – it comes up next time.'));
                }}
              >
                {t('Practise this position')}
              </button>
            );
          } else if (deviation.type === 'opponentLeft') {
            text = t('Your opponent left your repertoire with %@. You have no prepared reply yet.', san(deviation.played));
            action = <button type="button" onClick={() => openBuilder(side, game.moves.slice(0, deviation.ply + 1))}>{t('Prepare a reply')}</button>;
          } else if (deviation.plies >= game.moves.length) {
            text = t('The whole game stayed in your repertoire.');
          } else {
            text = plural(Math.ceil(deviation.plies / 2), 'In your repertoire for 1 move – then your prepared lines end.', 'In your repertoire for %lld moves – then your prepared lines end.');
            action = <button type="button" onClick={() => openBuilder(side, game.moves.slice(0, deviation.plies))}>{t('Extend your repertoire here')}</button>;
          }
          return (
            <div class="row" key={game.id}>
              <span>{side === 'white' ? '⚪' : '⚫'}</span>
              <div class="grow">
                <div class="title">
                  <a href={`#/game/${encodeURIComponent(game.id)}`}>{opponent}</a> <span class="muted small">{formatDate(game.date)}</span>
                </div>
                <div class="subtitle">{text}</div>
              </div>
              {action}
            </div>
          );
        })}
      </Section>
    </div>
  );
}
