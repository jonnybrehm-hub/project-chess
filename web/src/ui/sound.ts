// Move sounds synthesised with Web Audio, the same formulas as the iPhone app (no audio files).
import type { GameStatus, PlayedMove } from '../core/types';
import { settings } from '../store/settings';

type Effect = 'move' | 'capture' | 'castle' | 'check' | 'gameEnd';

let context: AudioContext | null = null;
const buffers = new Map<Effect, AudioBuffer>();

function noise(t: number) {
  const x = Math.sin(t * 129898 + 78.233) * 43758.5453;
  return (x - Math.floor(x)) * 2 - 1;
}

function knock(t: number, pitch: number, gain: number) {
  if (t < 0) return 0;
  const body = Math.sin(2 * Math.PI * pitch * t) * Math.exp(-t / 0.018);
  const click = noise(t) * Math.exp(-t / 0.0025);
  return gain * (0.8 * body + 0.5 * click);
}

function tone(t: number, frequency: number, decay: number, gain: number) {
  if (t < 0) return 0;
  return gain * Math.min(1, t / 0.004) * Math.sin(2 * Math.PI * frequency * t) * Math.exp(-t / decay);
}

const recipes: Record<Effect, [number, (t: number) => number]> = {
  move: [0.09, (t) => knock(t, 320, 0.55)],
  capture: [0.14, (t) => knock(t, 240, 0.6) + knock(t - 0.012, 180, 0.45)],
  castle: [0.22, (t) => knock(t, 320, 0.5) + knock(t - 0.1, 300, 0.5)],
  check: [0.25, (t) => knock(t, 320, 0.45) + tone(t - 0.02, 880, 0.07, 0.25)],
  gameEnd: [0.8, (t) => tone(t, 659, 0.25, 0.25) + tone(t - 0.15, 880, 0.3, 0.25)],
};

function play(effect: Effect) {
  if (!settings.value.soundEnabled) return;
  context ??= new AudioContext();
  let buffer = buffers.get(effect);
  if (!buffer) {
    const [duration, sample] = recipes[effect];
    const rate = context.sampleRate;
    buffer = context.createBuffer(1, Math.floor(duration * rate), rate);
    const data = buffer.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = Math.max(-1, Math.min(1, sample(i / rate)));
    buffers.set(effect, buffer);
  }
  const source = context.createBufferSource();
  source.buffer = buffer;
  source.connect(context.destination);
  source.start();
}

export function playMoveSound(move: PlayedMove, status?: GameStatus) {
  if (status && status.type !== 'ongoing') play('gameEnd');
  else if (move.givesCheck) play('check');
  else if (move.isCastle) play('castle');
  else if (move.captured) play('capture');
  else play('move');
}
