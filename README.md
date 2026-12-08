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
| Bonus. KVM | `kvm/` | _todo_ |

AI usage is declared per task in each doc and in [AI-REFLECTION.md](AI-REFLECTION.md).
