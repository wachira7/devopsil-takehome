const express = require('express');
const { notesRouter } = require('./routes/notes');

// The pool is passed in rather than created here, so tests can supply a fake one.
function createApp(pool) {
  const app = express();
  app.disable('x-powered-by'); // don't advertise the framework in response headers
  app.use(express.json({ limit: '100kb' }));

  app.get('/', (_req, res) => {
    res.json({ service: 'notes-api', endpoints: ['/notes', '/healthz', '/readyz'] });
  });

  // Liveness: the process is up and serving HTTP.
  app.get('/healthz', (_req, res) => res.json({ status: 'ok' }));

  // Readiness: the app can also reach the database.
  app.get('/readyz', async (_req, res) => {
    try {
      await pool.query('SELECT 1');
      res.json({ status: 'ready' });
    } catch {
      res.status(503).json({ status: 'database unavailable' });
    }
  });

  app.use('/notes', notesRouter(pool));

  app.use((_req, res) => res.status(404).json({ error: 'not found' }));

  // Express 5 forwards rejected promises from async handlers here.
  // Log the detail server-side; return a generic message so internals don't leak.
  app.use((err, _req, res, _next) => {
    if (err.type === 'entity.parse.failed') return res.status(400).json({ error: 'invalid JSON' });
    console.error(err);
    res.status(500).json({ error: 'internal server error' });
  });

  return app;
}

module.exports = { createApp };
