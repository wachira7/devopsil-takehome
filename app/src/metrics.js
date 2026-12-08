const http = require('node:http');
const client = require('prom-client');

// Prometheus metrics for the app (Task 7).
//
// Each call makes its own registry instead of using prom-client's global one,
// so tests can build several apps without "metric already registered" errors.
function createMetrics() {
  const registry = new client.Registry();

  // Process metrics: CPU, resident memory, heap, event-loop lag, open handles.
  client.collectDefaultMetrics({ register: registry });

  const requests = new client.Counter({
    name: 'http_requests_total',
    help: 'HTTP requests handled, by method, route and status code',
    labelNames: ['method', 'route', 'status'],
    registers: [registry],
  });

  // Bucket edges include 1 s, the latency alert threshold, so the p95
  // estimate is accurate right where the alert decides.
  const duration = new client.Histogram({
    name: 'http_request_duration_seconds',
    help: 'Time from receiving a request to finishing the response',
    labelNames: ['method', 'route', 'status'],
    buckets: [0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
    registers: [registry],
  });

  function middleware(req, res, next) {
    const stopTimer = duration.startTimer();
    res.on('finish', () => {
      // Label by the route pattern ("/notes/:id"), never the raw URL
      // ("/notes/123"): every distinct label value is a new time series, so
      // raw URLs would grow Prometheus's memory without limit. Requests that
      // matched no route (static files, 404s) share the label "other".
      // mountPath is set in app.js (req.baseUrl is already reset by now).
      let route = 'other';
      if (req.route) {
        const base = res.locals.mountPath || '';
        route = base && req.route.path === '/' ? base : base + req.route.path;
      }
      const labels = { method: req.method, route, status: String(res.statusCode) };
      requests.inc(labels);
      stopTimer(labels);
    });
    next();
  }

  // Serves /metrics on its own port. That port is not published by Docker or
  // proxied by Nginx (which forwards everything under /app/ to port 3000), so
  // only Prometheus, on the internal Docker network, can read it.
  function listen(port) {
    const server = http.createServer(async (req, res) => {
      if (req.method !== 'GET' || req.url !== '/metrics') {
        res.writeHead(404).end();
        return;
      }
      res.writeHead(200, { 'Content-Type': registry.contentType });
      res.end(await registry.metrics());
    });
    return server.listen(port);
  }

  return { registry, middleware, listen };
}

module.exports = { createMetrics };
