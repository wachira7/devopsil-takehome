# DevOps Take-Home — Savannah Informatics

A small Node.js/Express notes API backed by PostgreSQL, used as the workload for
containerisation, AWS infrastructure (Terraform), CI/CD and monitoring tasks.

| Task | Folder | Docs |
|------|--------|------|
| 1. Version control | `app/` | [docs/task1-git.md](docs/task1-git.md) |
| 2. Docker | `app/Dockerfile`, `docker-compose.yml` | [docs/task2-docker.md](docs/task2-docker.md) |
| 3. Cloud VM | `infra/cloud-init.yaml` | [docs/task3-cloud-vm.md](docs/task3-cloud-vm.md) |
| 4. Cloud storage | `infra/storage.tf` | [docs/task4-storage.md](docs/task4-storage.md) |
| 5. IaC | `infra/*.tf` | [docs/task5-iac.md](docs/task5-iac.md) |
| 6. CI/CD | `.github/workflows/`, `deploy/` | [docs/task6-cicd.md](docs/task6-cicd.md) |
| 7. SRE | `deploy/monitoring/`, `infra/alerting.tf` | [docs/task7-monitoring.md](docs/task7-monitoring.md), [docs/incident-response.md](docs/incident-response.md) |
| Bonus. KVM | — | Not attempted (time) |

AI usage is declared per task in each doc and in [AI-REFLECTION.md](AI-REFLECTION.md).

## Time spent

Reported as actually spent, not rounded down. Working sessions were timed as they happened
(start and stop logged in my notes); the other lines are my own estimates of time spent
outside those sessions.

| Session | Time | Work |
|---|---|---|
| 2026-12-03 | 22:45–23:55 (1 h 10) | Tasks 1–2 |
| 2026-12-04 | 08:55–10:55 (2 h 00) | Docs 1–2, AWS setup, Tasks 3 and 5 |
| 2026-12-04 | 22:02–01:22 (3 h 20) | Testing and docs, Tasks 3 and 5 |
| 2026-12-07 | 20:55–23:20 (2 h 25) | Tasks 4 and 6 |
| 2026-12-08 | 00:31–01:58 (1 h 27) | Rollback test, screenshots, docs 4 and 6 |
| 2026-12-08 | 23:00–02:40 (3 h 40) | Task 7 |
| 2026-12-09 | 14:13–15:35 (1 h 22) | AI reflection, final review |

| Part | Time |
|---|---|
| Working sessions (above) | 15 h 24 |
| Planning (reading the brief, tracker sheet) | 2 h 00 |
| AWS console setup (root key, IAM user, billing alarm) | 0 h 30 |
| Own testing outside sessions | 1 h 00 |
| Reading and reviewing code outside sessions | 1 h 30 |
| **Total** | **20 h 24** |

The bonus KVM task was not attempted.
