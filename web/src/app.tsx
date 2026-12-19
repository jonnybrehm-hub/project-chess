import { useEffect } from 'preact/hooks';
import { AnalysisPage } from './pages/Analysis';
import { GamesPage } from './pages/Games';
import { ReviewPage } from './pages/Review';
import { RetryPage } from './pages/Retry';
import { OpeningsPage } from './pages/Openings';
import { LessonPage } from './pages/Lesson';
import { PracticePage } from './pages/Practice';
import { PlayOutPage } from './pages/PlayOut';
import { BuilderPage } from './pages/Builder';
import { CheckPage } from './pages/Check';
import { SettingsPage } from './pages/Settings';
import { analyzer } from './engine/analyzer';
import { loadGames } from './store/games';
import { loadOpenings } from './store/openings';
import { settings } from './store/settings';
import { route, toastText } from './ui/components';
import { t } from './ui/i18n';

const nav = [
  { path: '/openings', icon: '📖', title: 'Openings' },
  { path: '/games', icon: '♟', title: 'Games' },
  { path: '/analysis', icon: '🔍', title: 'Analysis' },
  { path: '/settings', icon: '⚙', title: 'Settings' },
];

export function App() {
  useEffect(() => {
    loadGames();
    loadOpenings();
  }, []);
  useEffect(() => {
    document.documentElement.lang = settings.value.language;
  }, [settings.value.language]);

  const [page, ...params] = route.value.split('/').filter(Boolean);
  const queued = analyzer.queue.value.length;

  return (
    <div class="app">
      <nav class="sidebar">
        <div class="brand">
          <img src="./icon.png" alt="" />
          <span>Project Chess</span>
        </div>
        {nav.map((item) => (
          <a key={item.path} href={`#${item.path}`} class={`nav-item ${route.value.startsWith(item.path) || (page === 'game' && item.path === '/games') || (['lesson', 'practice', 'builder', 'check', 'playout'].includes(page) && item.path === '/openings') || (page === 'retry' && item.path === '/games') ? 'active' : ''}`}>
            <span class="nav-icon">{item.icon}</span>
            <span class="nav-title">{t(item.title)}</span>
          </a>
        ))}
        {queued > 0 && (
          <div class="nav-status" title={t('Analyzing games: %lld left', queued)}>
            <span class="spinner" />
            <span class="nav-title">{t('Analyzing games: %lld left', queued)}</span>
          </div>
        )}
      </nav>
      <main class="content">
        {page === 'analysis' ? (
          <AnalysisPage />
        ) : page === 'games' ? (
          <GamesPage />
        ) : page === 'game' ? (
          <ReviewPage id={decodeURIComponent(params[0] ?? '')} />
        ) : page === 'retry' ? (
          <RetryPage gameID={params[0] ? decodeURIComponent(params[0]) : undefined} />
        ) : page === 'lesson' ? (
          <LessonPage id={params[0] ?? ''} />
        ) : page === 'practice' ? (
          <PracticePage side={params[0] === 'black' ? 'black' : 'white'} />
        ) : page === 'playout' ? (
          <PlayOutPage />
        ) : page === 'builder' ? (
          <BuilderPage side={params[0] === 'black' ? 'black' : 'white'} />
        ) : page === 'check' ? (
          <CheckPage />
        ) : page === 'settings' ? (
          <SettingsPage />
        ) : (
          <OpeningsPage />
        )}
      </main>
      {toastText.value && <div class="toast">{toastText.value}</div>}
    </div>
  );
}
