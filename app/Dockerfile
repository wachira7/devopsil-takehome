# syntax=docker/dockerfile:1

# ---- Stage 1: install production dependencies only ----
FROM node:24-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
# npm ci installs exactly what the lockfile pins; --omit=dev leaves out test tools
RUN npm ci --omit=dev && npm cache clean --force

# ---- Stage 2: minimal runtime image ----
FROM node:24-alpine AS runtime
ENV NODE_ENV=production \
    PORT=3000
WORKDIR /app

# Copy only what the app needs at runtime. Files stay owned by root, so the
# app user cannot modify its own code if the process is compromised.
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY src ./src
COPY db ./db
COPY public ./public

# The official image ships a non-root "node" user (uid 1000); run as that.
USER node

# 3000: the app. 9464: Prometheus metrics, for the internal Docker network only
# (EXPOSE documents ports; it does not publish them).
EXPOSE 3000 9464

# Docker marks the container unhealthy if /healthz stops answering.
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD wget -qO- http://127.0.0.1:3000/healthz || exit 1

# Exec form: node runs as PID 1 and receives SIGTERM directly from docker stop
# (via "npm start" the signal would go to npm, not to node).
CMD ["node", "src/server.js"]
