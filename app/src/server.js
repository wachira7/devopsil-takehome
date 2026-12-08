const { createApp } = require('./app');
const { createPool, migrate } = require('./db');
const { createMetrics } = require('./metrics');

const PORT = Number(process.env.PORT || 3000);
const METRICS_PORT = Number(process.env.METRICS_PORT || 9464);

async function main() {
  const pool = createPool();
  await migrate(pool);

  const metrics = createMetrics();
  const metricsServer = metrics.listen(METRICS_PORT);

  const server = createApp(pool, { metrics }).listen(PORT, () => {
    console.log(`notes-api listening on port ${PORT} (metrics on ${METRICS_PORT})`);
  });

  // docker stop sends SIGTERM: finish in-flight requests and close DB
  // connections instead of being killed mid-request.
  const shutdown = (signal) => {
    console.log(`${signal} received, shutting down`);
    metricsServer.close();
    server.close(() => pool.end().then(() => process.exit(0)));
    setTimeout(() => process.exit(1), 10_000).unref();
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

main().catch((err) => {
  console.error('startup failed:', err.message);
  process.exit(1);
});
