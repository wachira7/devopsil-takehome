const express = require('express');

// Returns an error message, or null if the input is valid.
function validateNote({ title, body } = {}) {
  if (typeof title !== 'string' || title.trim() === '') return 'title is required';
  if (title.length > 200) return 'title must be at most 200 characters';
  if (body !== undefined && typeof body !== 'string') return 'body must be a string';
  return null;
}

function parseId(raw) {
  const id = Number(raw);
  return Number.isInteger(id) && id > 0 ? id : null;
}

// All queries use $1-style parameters, so user input is never concatenated
// into SQL (prevents SQL injection).
function notesRouter(pool) {
  const router = express.Router();

  router.get('/', async (_req, res) => {
    const { rows } = await pool.query('SELECT * FROM notes ORDER BY id DESC LIMIT 100');
    res.json(rows);
  });

  router.get('/:id', async (req, res) => {
    const id = parseId(req.params.id);
    if (!id) return res.status(400).json({ error: 'invalid id' });
    const { rows } = await pool.query('SELECT * FROM notes WHERE id = $1', [id]);
    if (rows.length === 0) return res.status(404).json({ error: 'not found' });
    res.json(rows[0]);
  });

  router.post('/', async (req, res) => {
    const error = validateNote(req.body);
    if (error) return res.status(400).json({ error });
    const { rows } = await pool.query(
      'INSERT INTO notes (title, body) VALUES ($1, $2) RETURNING *',
      [req.body.title.trim(), req.body.body ?? ''],
    );
    res.status(201).json(rows[0]);
  });

  router.put('/:id', async (req, res) => {
    const id = parseId(req.params.id);
    if (!id) return res.status(400).json({ error: 'invalid id' });
    const error = validateNote(req.body);
    if (error) return res.status(400).json({ error });
    const { rows } = await pool.query(
      'UPDATE notes SET title = $1, body = $2, updated_at = NOW() WHERE id = $3 RETURNING *',
      [req.body.title.trim(), req.body.body ?? '', id],
    );
    if (rows.length === 0) return res.status(404).json({ error: 'not found' });
    res.json(rows[0]);
  });

  router.delete('/:id', async (req, res) => {
    const id = parseId(req.params.id);
    if (!id) return res.status(400).json({ error: 'invalid id' });
    const { rowCount } = await pool.query('DELETE FROM notes WHERE id = $1', [id]);
    if (rowCount === 0) return res.status(404).json({ error: 'not found' });
    res.status(204).end();
  });

  return router;
}

module.exports = { notesRouter, validateNote };
