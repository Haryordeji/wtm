import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Request } from 'express';
import { ApiError, bodyString, isStorableText, parseDateOnly, queryString, redactPath } from './http.util';

const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    return e instanceof ApiError ? `${e.status} ${e.code}` : `other: ${(e as Error).message}`;
  }
  return 'ok';
};

test('storable text: NUL and lone surrogates are refused, real text is fine', () => {
  assert.equal(isStorableText('Maya'), true);
  assert.equal(isStorableText('Zoë 🍸 東京'), true); // emoji are surrogate pairs
  assert.equal(isStorableText(''), true);
  assert.equal(isStorableText('A\u0000B'), false);
  assert.equal(isStorableText('A\uD800B'), false); // high surrogate alone
  assert.equal(isStorableText('A\uDC00B'), false); // low surrogate alone
  assert.equal(isStorableText('\uD83C'), false); // half an emoji at the end
  assert.equal(isStorableText('\uDF78\uD83C'), false); // a pair in the wrong order
});

test('bodyString refuses unstorable text with 400 INVALID_INPUT, after the usual checks', () => {
  assert.equal(code(() => bodyString({ firstName: 'A\u0000B' }, 'firstName')), '400 INVALID_INPUT');
  assert.equal(code(() => bodyString({ note: 'x\uD800' }, 'note', { optional: true })), '400 INVALID_INPUT');
  assert.equal(bodyString({ firstName: '  Zoë 🍸 ' }, 'firstName'), 'Zoë 🍸');
  assert.equal(code(() => bodyString({ firstName: 7 }, 'firstName')), '400 INVALID_FIELD');
  assert.equal(code(() => bodyString({}, 'firstName')), '400 MISSING_FIELD');
  assert.equal(bodyString({}, 'note', { optional: true }), null);
  assert.equal(code(() => bodyString([[[]]], 'phoneNumber')), '400 MISSING_FIELD'); // any JSON shape
});

test('queryString refuses unstorable text with 400 INVALID_INPUT', () => {
  const req = (query: Record<string, unknown>) => ({ query }) as unknown as Request;
  assert.equal(code(() => queryString(req({ q: 'ab\u0000cd' }), 'q')), '400 INVALID_INPUT');
  assert.equal(queryString(req({ q: ' bar ' }), 'q'), 'bar');
  assert.equal(queryString(req({ q: ['a', 'b'] }), 'q'), null);
  assert.equal(queryString(req({}), 'q'), null);
});

test('parseDateOnly accepts real calendar dates only', () => {
  assert.equal(parseDateOnly('2001-02-28')?.toISOString(), '2001-02-28T00:00:00.000Z');
  assert.equal(parseDateOnly('2004-02-29')?.toISOString(), '2004-02-29T00:00:00.000Z'); // leap year
  assert.equal(parseDateOnly('2001-02-29'), null);
  assert.equal(parseDateOnly('2001-02-30'), null); // new Date() would say March 2
  assert.equal(parseDateOnly('2001-04-31'), null);
  assert.equal(parseDateOnly('2001-13-01'), null);
  assert.equal(parseDateOnly('2001-00-10'), null);
  assert.equal(parseDateOnly('0099-05-05'), null); // Date.UTC maps years 0-99 to 19xx
  assert.equal(parseDateOnly('2001-2-3'), null);
  assert.equal(parseDateOnly('2001-02-03T00:00:00Z'), null);
  assert.equal(parseDateOnly(' 2001-02-03'), null);
});

test('redactPath hides vote link tokens and ids, and nothing else', () => {
  assert.equal(redactPath('/p/AbC_d-123xyz'), '/p/:token');
  assert.equal(redactPath('/P/AbC_d-123xyz'), '/P/:token'); // Express routes are case-insensitive
  assert.equal(redactPath('/api/v1/public/picks/AbC_d-123xyz'), '/api/v1/public/picks/:token');
  assert.equal(redactPath('/api/v1/public/picks/AbC_d-123xyz/vote'), '/api/v1/public/picks/:token/vote');
  assert.equal(redactPath('//p/AbC_d-123xyz'), '//p/:token');
  assert.equal(redactPath('/api/v1/picks/6f1c0d36-6e9a-4b8e-9d0e-1a2b3c4d5e6f/vote'), '/api/v1/picks/:id/vote');
  assert.equal(redactPath('/api/v1/venues/6F1C0D36-6E9A-4B8E-9D0E-1A2B3C4D5E6F/dismissal'), '/api/v1/venues/:id/dismissal');
  assert.equal(redactPath('/api/v1/venues/search'), '/api/v1/venues/search');
  assert.equal(redactPath('/health'), '/health');
});
