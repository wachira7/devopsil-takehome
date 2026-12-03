const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');

// Connection settings come only from environment variables (see .env.example),
// so no credentials live in the code or the image.
function createPool() {
  return new Pool({
    host: process.env.DB_HOST || 'localhost',
    port: Number(process.env.DB_PORT || 5432),
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    database: process.env.DB_NAME,
    max: 10,
  });
}

// Applies db/schema.sql. The schema uses IF NOT EXISTS, so running it on every
// start is safe and keeps the demo free of a separate migration tool.
async function migrate(pool) {
  const sql = fs.readFileSync(path.join(__dirname, '..', 'db', 'schema.sql'), 'utf8');
  await pool.query(sql);
}

module.exports = { createPool, migrate };
