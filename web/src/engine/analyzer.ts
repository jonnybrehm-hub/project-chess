// Analyses queued games one after another. Each game is split over several single-threaded
// Stockfish workers (positions are independent), separate from the analysis board's engine.
import { signal } from '@preact/signals';
import { recordStart } from '../core/games';
import { terminalEvaluation, type PositionEvaluation } from '../core/review';
import type { Position } from '../core/position';
import { games, saveReview } from '../store/games';
import { settings } from '../store/settings';
import { Engine } from './stockfish';

class GameAnalyzer {
  /** Game ids waiting; the first is analysed now. */
  readonly queue = signal<string[]>([]);
  /** Progress of the current game (0…1). */
  readonly progress = signal(0);
  readonly failed = signal(false);
  private running = false;
  private engines: Engine[] = [];

  enqueue(ids: string[], first = false) {
    const queue = this.queue.value;
    if (first) {
      const current = this.running ? queue[0] : undefined;
      const rest = queue.filter((id) => !ids.includes(id) && id !== current);
      this.queue.value = [...(current && !ids.includes(current) ? [current] : []), ...ids, ...rest];
    } else {
      this.queue.value = [...queue, ...ids.filter((id) => !queue.includes(id))];
    }
    void this.run();
  }

  remove(id: string) {
    if (this.running && this.queue.value[0] === id) return;
    this.queue.value = this.queue.value.filter((q) => q !== id);
  }

  isQueued = (id: string) => this.queue.value.includes(id);

  private async run() {
    if (this.running) return;
    this.running = true;
    try {
      while (this.queue.value.length > 0) {
        const id = this.queue.value[0];
        this.progress.value = 0;
        try {
          await this.analyze(id);
          this.failed.value = false;
        } catch {
          this.failed.value = true;
          this.queue.value = [];
          break;
        }
        this.queue.value = this.queue.value.filter((q) => q !== id);
      }
    } finally {
      this.running = false;
      this.progress.value = 0;
      // Free the workers' memory until the next game comes.
      this.engines.forEach((e) => e.terminate());
      this.engines = [];
    }
  }

  private async analyze(id: string) {
    const game = games.value.find((g) => g.id === id);
    if (!game) return;
    const positions: Position[] = [recordStart(game)];
    for (const uci of game.moves) {
      const next = positions[positions.length - 1].playing(uci);
      if (!next) break;
      positions.push(next);
    }
    if (positions.length < 2) return;
    const depth = settings.value.reviewDepth;
    const size = Math.max(1, Math.min(4, (navigator.hardwareConcurrency || 4) - 2));
    while (this.engines.length < size) this.engines.push(new Engine(16));
    await Promise.all(this.engines.map((e) => e.start()));

    const evaluations: PositionEvaluation[] = new Array(positions.length);
    let next = 0;
    let done = 0;
    const work = async (engine: Engine) => {
      while (next < positions.length) {
        const index = next++;
        const position = positions[index];
        let evaluation = terminalEvaluation(position);
        for (let attempt = 0; !evaluation && attempt < 3; attempt++) {
          const snapshot = await engine.evaluate(position.fen, { depth, movetime: 4000 }, 2);
          const best = snapshot?.lines[0];
          if (snapshot && best) {
            const second = snapshot.lines[1];
            evaluation = { score: best.score, pv: best.pv, secondScore: second?.score, secondMove: second?.pv[0], depth: snapshot.depth };
          }
        }
        if (!evaluation) throw new Error('Engine gave no result');
        evaluations[index] = evaluation;
        this.progress.value = ++done / positions.length;
      }
    };
    await Promise.all(this.engines.map(work));
    if (games.value.some((g) => g.id === id)) await saveReview(id, evaluations, depth);
  }
}

export const analyzer = new GameAnalyzer();
