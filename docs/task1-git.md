# Task 1 — Version control

## How to run / verify

**Repository:** https://github.com/wachira7/devopsil-takehome

```bash
git clone https://github.com/wachira7/devopsil-takehome.git
cd devopsil-takehome
git log --oneline                 # commit history, one logical change per commit

# Run the unit tests (no database needed, uses a fake pg pool)
cd app && npm ci && npm test && cd ..

# Run the full app with PostgreSQL (see Task 2)
cp .env.example .env              # then set a real DB_PASSWORD
docker compose up -d --build
```

Open http://localhost:3000 for the web UI, or use the API directly:

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/notes` | List notes (newest first, max 100) |
| GET | `/notes/:id` | Get one note |
| POST | `/notes` | Create: `{"title": "...", "body": "..."}` |
| PUT | `/notes/:id` | Update a note |
| DELETE | `/notes/:id` | Delete a note (204) |
| GET | `/healthz` | Liveness: process is up |
| GET | `/readyz` | Readiness: database reachable (503 if not) |

**Check that no secrets are committed:**
```bash
git ls-files | grep -E '(^|/)\.env$|\.pem$|tfstate|tfvars'   # should print nothing
```

**Project layout:**
```
app/
  src/server.js        entrypoint: runs schema, starts HTTP server, graceful shutdown
  src/app.js           Express app, health endpoints, error handler
  src/routes/notes.js  CRUD routes with validation and parameterised SQL
  src/db.js            pg connection pool from environment variables
  db/schema.sql        notes table (idempotent)
  public/index.html    static web UI
  test/                node:test + supertest
```

## Approach

- Decided to use AWS (free tier), Node/Express and a public repo.
- I picked Express because it is familiar and lightweight, which makes it much easier to explain and defend every line of code in a review.
- For the database, I went with Postgres because the data is structured and relational, and it offers great reliability.
- Developed a tracker excel plan to track the tasks.
- Developed a Google Sheet tracker to plan the project. AI drafted the initial plan and I edited it to fit the tasks. 
- Ensured gitguardian is active to ensure no secrets, or passwords or any other sensitive information is pushed.
- I asked myself whether an API alone truly felt like a complete 'web application', so I asked AI to add a minimal HTML page so anyone can test 
  and interact with it directly in a browser.
  

## Challenges

- Coming up with a database schema from scratch felt uncertain at first, so AI generated the initial single-table schema and I reviewed it to make sure the columns and constraints fit the app
- At first I expected deleting row id 1 to free up that ID for the next record, then I realised Postgres sequences strictly increment forward and never reuse deleted IDs to preserve data integrity (a general rule in relational databases to avoid ID collisions, even though this app has no foreign keys). AI helped me reason this out.
- The test script (node --test test/) initially failed with pass 0, fail 1 because Node couldn't find the test files under that path. Running npm test before committing caught the broken script right away and taught me to always run the test suite locally before pushing changes.


## AI use

- Prompted to come up with this simple notes app, with this tech stack, tests and commit messages
- Claude Code (Claude Opus 5.5) chose not to use an ORM because for a small app with just one table, using the pg driver with raw SQL keeps things completely transparent without the heavy abstraction of a tool like Prisma.
- Used AI to set up .gitignore from the first commit and provide an .env.example template so real secrets never end up in version control. On the backend, parameterised queries ($1) were used to prevent SQL injection and returned generic 500 errors so internal stack traces aren't leaked to users. On the frontend, user data was rendered with textContent instead of innerHTML to prevent XSS attacks.
