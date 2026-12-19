import { test } from 'node:test';
import assert from 'node:assert/strict';
import { RateLimiter } from './rate-limit.util';

test('allows max attempts per window, then refuses until the window ends', () => {
  const limiter = new RateLimiter(3, 1000);
  const t0 = 1_000_000;
  assert.deepEqual([1, 2, 3, 4, 5].map(() => limiter.take('a', t0)), [true, true, true, false, false]);
  assert.equal(limiter.take('b', t0), true); // keys are independent
  assert.equal(limiter.take('a', t0 + 999), false);
  assert.equal(limiter.take('a', t0 + 1000), true); // a new window
});

test('reset clears one key (a successful login)', () => {
  const limiter = new RateLimiter(1, 1000);
  limiter.take('a', 0);
  assert.equal(limiter.take('a', 1), false);
  limiter.reset('a');
  assert.equal(limiter.take('a', 2), true);
});

test('sweep drops expired windows, so the map does not grow forever', () => {
  const limiter = new RateLimiter(5, 1000);
  for (let i = 0; i < 100; i++) limiter.take(`k${i}`, i);
  assert.equal(limiter.size, 100);
  limiter.sweep(1050); // windows that started at 0..50 have ended
  assert.equal(limiter.size, 49);
  limiter.sweep(5000);
  assert.equal(limiter.size, 0);
});

test('a flood of distinct keys is capped: the oldest windows make room', () => {
  const limiter = new RateLimiter(5, 60_000, 10);
  for (let i = 0; i < 25; i++) limiter.take(`k${i}`, i);
  assert.equal(limiter.size, 10);
  // The newest keys are still counted.
  for (let n = 0; n < 4; n++) limiter.take('k24', 30);
  assert.equal(limiter.take('k24', 31), false);
});
