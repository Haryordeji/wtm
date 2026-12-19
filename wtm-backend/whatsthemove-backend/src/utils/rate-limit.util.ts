// In-memory fixed-window rate limits (single server, D-002).
//
// Keys are short by construction (a normalized phone number, a user id, an
// IP), expired windows are swept every few minutes, and each limiter has a
// hard cap on keys, so a flood of distinct keys can't grow memory without
// bound. Counts reset when the server restarts, which is fine for throttling.

const SWEEP_EVERY_MS = 5 * 60 * 1000;

export class RateLimiter {
  private windows = new Map<string, { count: number; start: number }>();

  constructor(
    readonly max: number,
    readonly windowMs: number,
    private readonly maxKeys = 50_000
  ) {
    limiters.add(this);
  }

  // Counts one attempt for the key. False once it's over the limit for the
  // current window (and every attempt after that counts too).
  take(key: string, now = Date.now()): boolean {
    const w = this.windows.get(key);
    if (w && now - w.start < this.windowMs) return ++w.count <= this.max;
    if (w) this.windows.delete(key);
    else if (this.windows.size >= this.maxKeys) this.makeRoom(now);
    this.windows.set(key, { count: 1, start: now });
    return this.max >= 1;
  }

  reset(key: string) {
    this.windows.delete(key);
  }

  sweep(now = Date.now()) {
    for (const [key, w] of this.windows) if (now - w.start >= this.windowMs) this.windows.delete(key);
  }

  get size() {
    return this.windows.size;
  }

  // Full of live windows: drop the oldest (the map keeps insertion order).
  private makeRoom(now: number) {
    this.sweep(now);
    for (const key of this.windows.keys()) {
      if (this.windows.size < this.maxKeys) break;
      this.windows.delete(key);
    }
  }
}

const limiters = new Set<RateLimiter>();

// unref: housekeeping must never keep the process (or a test run) alive.
setInterval(() => {
  const now = Date.now();
  for (const l of limiters) l.sweep(now);
}, SWEEP_EVERY_MS).unref();
