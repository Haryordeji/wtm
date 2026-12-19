// Every stored time is a timestamptz (D-041). Prisma gives a DateTime a
// `timestamp(3)` column unless told otherwise, and this database's session
// runs on New York time, so raw SQL would read such a column 4 or 5 hours
// off. A calendar date, like a birth date, is a `date`.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'fs';
import { join } from 'path';

test('every DateTime is a timestamptz or a date', () => {
  const schema = readFileSync(join(__dirname, 'schema.prisma'), 'utf8');
  const fields = schema.split('\n').filter((line) => /^\s+\w+\s+DateTime\??(\s|$)/.test(line));
  assert.ok(fields.length > 20, `read ${fields.length} DateTime fields`);
  const bare = fields.filter((line) => !/@db\.(Timestamptz\(3\)|Date)(\s|$)/.test(line)).map((line) => line.trim().split(/\s+/)[0]);
  assert.deepEqual(bare, []);
});
