const { test } = require('node:test');
const assert = require('node:assert/strict');
const request = require('supertest');
const { createApp } = require('../src/app');

// Minimal stand-in for pg.Pool: returns canned results and records queries.
function fakePool(result = { rows: [], rowCount: 0 }, { fail = false } = {}) {
  const calls = [];
  return {
    calls,
    async query(sql, params) {
      calls.push({ sql, params });
      if (fail) throw new Error('connection refused');
      return result;
    },
  };
}

test('GET /healthz returns ok without touching the database', async () => {
  const pool = fakePool();
  const res = await request(createApp(pool)).get('/healthz');
  assert.equal(res.status, 200);
  assert.equal(pool.calls.length, 0);
});

test('GET /readyz returns 503 when the database is down', async () => {
  const res = await request(createApp(fakePool(undefined, { fail: true }))).get('/readyz');
  assert.equal(res.status, 503);
});

test('POST /notes rejects a missing title', async () => {
  const pool = fakePool();
  const res = await request(createApp(pool)).post('/notes').send({ body: 'x' });
  assert.equal(res.status, 400);
  assert.equal(pool.calls.length, 0);
});

test('POST /notes inserts using parameterised SQL', async () => {
  const note = { id: 1, title: 'hello', body: '' };
  const pool = fakePool({ rows: [note], rowCount: 1 });
  const res = await request(createApp(pool)).post('/notes').send({ title: "  hello'; DROP TABLE notes;--" });
  assert.equal(res.status, 201);
  assert.match(pool.calls[0].sql, /VALUES \(\$1, \$2\)/);
  assert.equal(pool.calls[0].params[0], "hello'; DROP TABLE notes;--");
});

test('GET /notes/:id returns 404 for an unknown note and 400 for a bad id', async () => {
  const app = createApp(fakePool());
  assert.equal((await request(app).get('/notes/42')).status, 404);
  assert.equal((await request(app).get('/notes/abc')).status, 400);
});

test('database errors return a generic 500 without leaking details', async () => {
  const original = console.error;
  console.error = () => {};
  try {
    const res = await request(createApp(fakePool(undefined, { fail: true }))).get('/notes');
    assert.equal(res.status, 500);
    assert.deepEqual(res.body, { error: 'internal server error' });
  } finally {
    console.error = original;
  }
});

test('GET / serves the HTML frontend', async () => {
  const res = await request(createApp(fakePool())).get('/');
  assert.equal(res.status, 200);
  assert.match(res.headers['content-type'], /text\/html/);
});
