# Task 2 — Docker

## How to run / verify

**Files:** [app/Dockerfile](../app/Dockerfile), [app/.dockerignore](../app/.dockerignore), [docker-compose.yml](../docker-compose.yml), [.env.example](../.env.example)

```bash
cp .env.example .env                  # set a real DB_PASSWORD (.env is gitignored)
docker compose up -d --build          # build the image and start app + Postgres
docker compose ps                     # both services should show "(healthy)"
```

Open http://localhost:3000, or:
```bash
curl localhost:3000/healthz           # {"status":"ok"}
curl localhost:3000/readyz            # {"status":"ready"} (app can reach Postgres)
curl -X POST localhost:3000/notes -H 'Content-Type: application/json' \
  -d '{"title":"hello","body":"from docker"}'
curl localhost:3000/notes
```

**Build and run the image on its own (without compose):**
```bash
docker build -t notes-api ./app
docker run --rm -p 3000:3000 -e DB_HOST=<postgres-host> -e DB_USER=notes \
  -e DB_PASSWORD=<password> -e DB_NAME=notes notes-api
```

**Check the security properties:**
```bash
docker compose exec app id            # uid=1000(node): not running as root
docker compose port db 5432           # error: Postgres is not published to the host
docker compose port app 3000          # 127.0.0.1:3000: app only listens on localhost
docker inspect --format '{{.State.Health.Status}}' devopsil-takehome-app-1   # healthy
docker image ls notes-api:local       # image size (~250MB)
```

**Check readiness vs liveness, and graceful shutdown:**
```bash
docker compose stop db
curl -i localhost:3000/readyz         # 503: database unavailable
curl -i localhost:3000/healthz        # 200: process still alive
docker compose start db
docker compose restart app && docker compose logs app --tail 3   # "SIGTERM received, shutting down"
```

**Stop:**
```bash
docker compose down                   # keeps data in the pgdata volume
docker compose down -v                # also deletes the database
```

## Approach
- Split the Dockerfile into two stages so that the build stage (deps) uses npm ci --omit=dev with the lockfile to install only production dependencies, while the runtime stage skips npm completely and just copies over node_modules along with the app files (src, db, public, and package.json). Leaving npm's cache and install leftovers behind gives me a much smaller image with fewer packages to attack
- The container runs as node (USER node) because if the app is hacked, the attacker isn't root. Leaving the code files owned by root also means the app can't modify itself if compromised.
- I went with node:24-alpine because it's a small, official image on the current LTS. The main trade-off is that Alpine uses musl instead of glibc, which occasionally breaks native modules.
- Only the app is reachable from the host, and only on localhost, because it's bound to 127.0.0.1 so Nginx will be the public entry point. Postgres has no host port—it talks to the app over an internal network, persists data in a pgdata volume, and uses depends_on: service_healthy so the app waits until the database is ready
- No password is baked into the image; instead, it sits in a gitignored .env file, .dockerignore keeps it out of the image, and ${DB_PASSWORD:?} makes Compose refuse to start without it.

## Challenges
- Even with Alpine, the image sits around 250MB—mostly because the Node.js runtime itself (V8, binaries, and core libraries) takes up the bulk of that space alongside production dependencies.


## AI use
- AI wrote the whole docker workspace and I verified on the terminal that it worked
