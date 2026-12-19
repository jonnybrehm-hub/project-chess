// Stockfish 19 (stockfish.js "lite single", WebAssembly) in a Web Worker, speaking UCI.
// One search at a time per engine: a new request stops the running search, waits for its
// `bestmove`, then starts (like StockfishEngine.swift). Superseded requests resolve to null.
import { signal } from '@preact/signals';
import { parseInfo, type EngineScore } from '../core/engineScore';

export interface EngineLine {
  multiPV: number;
  depth: number;
  /** From the side to move. */
  score: EngineScore;
  pv: string[];
}

export interface Snapshot {
  depth: number;
  lines: EngineLine[];
  nps?: number;
  bestMove?: string;
}

export interface SearchLimit {
  depth?: number;
  movetime?: number;
}

interface Search {
  lines: Map<number, EngineLine>;
  depth: number;
  nps?: number;
  stopped: boolean;
  onUpdate?: (snapshot: Snapshot) => void;
  resolve: (snapshot: Snapshot | null) => void;
}

const ENGINE_URL = `${import.meta.env.BASE_URL}stockfish/stockfish.js`;

export class Engine {
  readonly state = signal<'idle' | 'starting' | 'ready' | 'failed'>('idle');
  private worker: Worker | null = null;
  private starting: Promise<void> | null = null;
  private waiters: { match: (line: string) => boolean; resolve: () => void }[] = [];
  private search: Search | null = null;
  private queue: Promise<unknown> = Promise.resolve();
  private generation = 0;

  constructor(private readonly hashMB = 32) {}

  start(): Promise<void> {
    this.starting ??= new Promise<void>((resolve, reject) => {
      this.state.value = 'starting';
      const fail = (error: unknown) => {
        this.state.value = 'failed';
        this.starting = null;
        this.worker?.terminate();
        this.worker = null;
        reject(error);
      };
      try {
        const worker = new Worker(ENGINE_URL);
        worker.onmessage = (event) => this.receive(String(event.data));
        worker.onerror = (event) => fail(event);
        this.worker = worker;
        const timeout = setTimeout(() => fail(new Error('Engine start timed out')), 30000);
        this.waitFor((l) => l === 'uciok')
          .then(() => {
            this.post(`setoption name Hash value ${this.hashMB}`);
            this.post('isready');
            return this.waitFor((l) => l === 'readyok');
          })
          .then(() => {
            clearTimeout(timeout);
            this.state.value = 'ready';
            resolve();
          });
        this.post('uci');
      } catch (error) {
        fail(error);
      }
    });
    return this.starting;
  }

  /** Searches `fen`. `onUpdate` receives every improvement. Null if superseded or stopped. */
  evaluate(fen: string, limit: SearchLimit, multiPV = 1, onUpdate?: (s: Snapshot) => void): Promise<Snapshot | null> {
    const generation = ++this.generation;
    this.stopSearch();
    const run = this.queue.then(async () => {
      if (generation !== this.generation) return null;
      await this.start();
      if (generation !== this.generation) return null;
      return new Promise<Snapshot | null>((resolve) => {
        this.search = { lines: new Map(), depth: 0, stopped: false, onUpdate, resolve };
        this.post(`setoption name MultiPV value ${multiPV}`);
        this.post(`position fen ${fen}`);
        const go = ['go'];
        if (limit.depth) go.push('depth', String(limit.depth));
        if (limit.movetime) go.push('movetime', String(Math.round(limit.movetime)));
        if (go.length === 1) go.push('infinite');
        this.post(go.join(' '));
      });
    });
    this.queue = run.catch(() => null);
    return run;
  }

  /** Stops the running search (its promise resolves to null). */
  stop() {
    this.generation++;
    this.stopSearch();
  }

  terminate() {
    this.stop();
    this.worker?.terminate();
    this.worker = null;
    this.starting = null;
    this.state.value = 'idle';
  }

  private stopSearch() {
    if (this.search && !this.search.stopped) {
      this.search.stopped = true;
      this.post('stop');
    }
  }

  private post(command: string) {
    this.worker?.postMessage(command);
  }

  private waitFor(match: (line: string) => boolean): Promise<void> {
    return new Promise((resolve) => this.waiters.push({ match, resolve }));
  }

  private receive(line: string) {
    for (const waiter of [...this.waiters]) {
      if (waiter.match(line)) {
        this.waiters.splice(this.waiters.indexOf(waiter), 1);
        waiter.resolve();
      }
    }
    const search = this.search;
    if (!search) return;
    if (line.startsWith('info')) {
      const info = parseInfo(line);
      if (!info || info.depth === undefined || !info.score || info.pv.length === 0) return;
      if (info.bound && search.lines.has(info.multiPV)) return;
      search.lines.set(info.multiPV, { multiPV: info.multiPV, depth: info.depth, score: info.score, pv: info.pv });
      search.depth = Math.max(search.depth, info.depth);
      search.nps = info.nps ?? search.nps;
      if (!search.stopped) search.onUpdate?.(snapshotOf(search));
    } else if (line.startsWith('bestmove')) {
      this.search = null;
      const snapshot = snapshotOf(search);
      const best = line.split(/\s+/)[1];
      if (best && best !== '(none)') snapshot.bestMove = best;
      search.resolve(search.stopped ? null : snapshot);
    }
  }
}

function snapshotOf(search: Search): Snapshot {
  const lines = [...search.lines.values()].sort((a, b) => a.multiPV - b.multiPV);
  return { depth: search.depth, lines, nps: search.nps };
}

/** The engine for the analysis board, bots and puzzles. Game reviews use their own engines. */
export const engine = new Engine(64);
