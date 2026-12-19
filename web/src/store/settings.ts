import { signal } from '@preact/signals';
import type { NotationStyle } from '../core/notation';

export interface Settings {
  language: 'de' | 'en';
  notation: NotationStyle;
  boardColors: 'green' | 'brown' | 'blue';
  showCoordinates: boolean;
  soundEnabled: boolean;
  showBestMoveArrow: boolean;
  engineDepth: number;
  engineSeconds: number;
  engineLines: number;
  reviewDepth: number;
  autoAnalyze: boolean;
  chessComUsername: string;
  playOutElo: number;
}

const defaults: Settings = {
  language: 'de',
  notation: 'german',
  boardColors: 'green',
  showCoordinates: true,
  soundEnabled: true,
  showBestMoveArrow: true,
  engineDepth: 22,
  engineSeconds: 10,
  engineLines: 3,
  reviewDepth: 14,
  autoAnalyze: true,
  chessComUsername: '',
  playOutElo: 1500,
};

const KEY = 'projectChess.settings';

function load(): Settings {
  try {
    return { ...defaults, ...JSON.parse(localStorage.getItem(KEY) ?? '{}') };
  } catch {
    return defaults;
  }
}

export const settings = signal<Settings>(load());

export function updateSettings(patch: Partial<Settings>) {
  settings.value = { ...settings.value, ...patch };
  localStorage.setItem(KEY, JSON.stringify(settings.value));
}

export const boardPalettes: Record<Settings['boardColors'], { light: string; dark: string }> = {
  green: { light: '#eeeed2', dark: '#769656' },
  brown: { light: '#f0d9b5', dark: '#b58863' },
  blue: { light: '#dee3e6', dark: '#8ca2ad' },
};
