# Task 7 — Site reliability engineering (monitoring, alerting, incident response)

## What was built

| Requirement | How it is met |
|---|---|
| Monitoring tools | Prometheus, Grafana, Alertmanager, node_exporter, cAdvisor and blackbox_exporter, as a separate compose project on the VM ([deploy/monitoring/](../deploy/monitoring/)). The app serves its own metrics ([app/src/metrics.js](../app/src/metrics.js)) |
| Alerts for critical metrics | 9 Prometheus rules ([alerts.yml](../deploy/monitoring/prometheus/alerts.yml)), emailed by Alertmanager through Gmail; plus a CloudWatch alarm for the VM itself ([infra/alerting.tf](../infra/alerting.tf)) |
| Incident response procedures | [incident-response.md](incident-response.md). Every alert email links to its section |

### How it fits together

```
                 ┌──────────────────────── EC2 VM ─────────────────────────────┐
 users ── :80 ──▶│ Nginx ──▶ app :3000          app :9464 /metrics (internal)  │
                 │   ▲                                ▲                        │
                 │   │ probes /app/healthz, /app/readyz  scrape                │
                 │ blackbox_exporter ◀──┐             │                        │
                 │ node_exporter ◀──────┼── Prometheus ── rules ──▶ Alertmanager ── SMTP :587 ──▶ Gmail
                 │ cAdvisor ◀───────────┘      ▲                                │
                 │                        Grafana (127.0.0.1:3001)              │
                 └─────────────────────────────────────────────────────────────┘
 AWS status checks ──▶ CloudWatch alarm ──▶ SNS ──▶ email      (works even if the VM is dead)
```

### What is monitored and when it alerts

| Alert | Signal | Fires when | Severity |
|---|---|---|---|
| AppDown | blackbox probe of `/app/healthz` through Nginx | fails for 1 min | critical |
| AppNotReady | blackbox probe of `/app/readyz` (needs the database) | fails for 2 min | critical |
| HighErrorRate | app `http_requests_total` | over 5% of user requests return 5xx (5 min window), for 2 min | warning |
| HighLatency | app `http_request_duration_seconds` | p95 over 1 s for 10 min | warning |
| DiskSpaceLow | node_exporter | root disk under 15% free for 5 min | warning |
| MemoryLow | node_exporter | under 10% of memory available for 10 min | warning |
| HighCPU | node_exporter | CPU over 90% for 15 min (t3 credits run out, then extra CPU is billed: the VM uses "unlimited" credit mode) | warning |
| ContainerRestarting | cAdvisor `container_start_time_seconds` | more than 2 restarts in 15 min | warning |
| TargetDown | Prometheus `up` | a scrape target down for 5 min (monitoring partly blind) | warning |
| VM status check (CloudWatch) | `AWS/EC2 StatusCheckFailed` | failing, or no data, for 2 min | — |

Health-check traffic is left out of the error and latency rules: it is probe traffic, not
users, and `/readyz` returning 503 is already AppNotReady.

Alertmanager groups alerts by name, waits 30 s to batch alerts that start together, re-sends
a still-firing critical alert hourly (warnings every 4 h) and emails again when it resolves.
While AppDown fires, AppNotReady, HighErrorRate, HighLatency and the app's TargetDown are
suppressed: one outage, one email.

### Security

| Concern | How it is handled |
|---|---|
| Exposure of the monitoring UIs | Prometheus, Alertmanager and Grafana are published on `127.0.0.1` only and reached through an SSH tunnel. The site has no TLS, so no login page is served over plain HTTP |
| Exposure of exporters and app metrics | Exporters publish no port. The app's metrics are on a separate port (9464) that Docker does not publish and Nginx does not proxy, so `/app/metrics` returns 404 |
| SMTP password | Gmail app password, stored by hand as an SSM SecureString (never in Git, Terraform state or chat). `monitoring.sh` writes it to a file readable only by Alertmanager's user (mode 600) |
| Alert address | Kept out of this public repo: SSM String parameter, filled into the Alertmanager config on the VM |
| What the VM may read | The two alerting parameters, named one by one, not `/devopsil/*` |
| Outbound network | One extra egress rule: TCP 587 (SMTP submission). Sending through SNS instead was rejected: containers would need the metadata hop limit raised to 2, giving every container the VM's IAM role |
| cAdvisor | Mounts the Docker and containerd sockets, which is root-equivalent (see Known limits) |
| Memory | Each monitoring container has a memory cap, so one cannot starve the app on the 1 GB VM |

## How to run / verify

One-time setup:

```bash
# Gmail app password (needs 2-step verification), stored without echoing or shell history:
read -rs SMTP_PW && aws ssm put-parameter --profile devopsil --region us-east-1 \
  --name /devopsil/alertmanager/smtp_password --type SecureString --value "${SMTP_PW// /}"; unset SMTP_PW

cd infra
echo 'alert_email = "you@gmail.com"' >> terraform.tfvars
terraform apply        # SNS topic + subscription, CloudWatch alarm, email parameter, IAM, egress 587
# then click the confirmation link AWS emails you
```

Deploy: `git push`. The pipeline validates the config with `promtool` and `amtool`, deploys the
app, then installs the monitoring stack over SSM ([monitoring.sh](../deploy/monitoring/monitoring.sh)).

Open the UIs:

```bash
ssh -L 3001:127.0.0.1:3001 -L 9090:127.0.0.1:9090 -L 9093:127.0.0.1:9093 ubuntu@98.85.1.229
sudo cat /opt/monitoring/secrets/grafana/admin_password   # Grafana user: admin
# http://localhost:3001 (Grafana, "Notes app overview")
# http://localhost:9090/alerts (Prometheus)   http://localhost:9093 (Alertmanager)
```

Test the alert path:

```bash
docker stop notes-app-1     # AppDown fires after 1 min, email ~30 s later
docker start notes-app-1    # RESOLVED email within ~5 min

aws cloudwatch set-alarm-state --profile devopsil --region us-east-1 \
  --alarm-name devopsil-web-status-check-failed --state-value ALARM --state-reason "Manual test"
```

## Verified

- **2026-12-08, locally** (whole stack against the local app): all targets up; crashing the
  app container 3 times fired ContainerRestarting; AppDown fired and AppNotReady was
  suppressed; Alertmanager reached `smtp.gmail.com:587` (login refused with a dummy password).
- **2026-12-09, run `48160993744`:** stack running on the VM, 8/8 targets up, 9 rules loaded,
  cAdvisor sees all 8 containers. Monitoring uses about 140 MB of RAM. From the internet,
  ports 3001, 9090, 9093, 9100, 9115, 8080 and 9464 are closed and `/app/metrics` is 404.
- **2026-12-09, outage test** (after run `48169471315`): `docker stop notes-app-1` at about
  00:52. AppDown fired after 1 min and the email arrived at 00:54 (Alertmanager: 1 sent,
  0 failed). TargetDown for the app fired at 00:59 and was suppressed; no second email.
  After `docker start`, the RESOLVED email arrived at 01:09.
- **2026-12-09, CloudWatch alarm:** forced to ALARM at 01:11:26, back to OK at 01:11:57;
  both state changes published to SNS successfully.

## Screenshots

Grafana dashboard, healthy:

![Dashboard healthy](screenshots/task7-dashboard-healthy.png)

During the outage test: the app and readiness probes down, 2 alerts firing:

![Dashboard during outage](screenshots/task7-dashboard-outage.png)

Prometheus: AppDown firing, AppNotReady firing, TargetDown (the app's metrics target) pending:

![Prometheus alerts](screenshots/task7-prometheus-alerts.png)

Alertmanager: only AppDown is active; AppNotReady is hidden because it is inhibited by AppDown:

![Alertmanager](screenshots/task7-alertmanager.png)

The alert email, and the resolved email after the app was started again:

![Firing email](screenshots/task7-email-firing.png)

![Resolved email](screenshots/task7-email-resolved.png)

The CloudWatch alarm, which works even if the VM is dead, forced into ALARM as a test
(reason "Manual test of the alert path"); it returned to OK at the next check 31 s later:

![CloudWatch alarm email](screenshots/task7-cloudwatch-alarm-email.png)

## Known limits

- **Monitoring runs on the VM it monitors.** It shares the 1 GB of memory, and if the VM dies
  Prometheus and Alertmanager die with it. The CloudWatch alarm covers that case, but only at
  the level of AWS status checks, not the app.
- **cAdvisor can control Docker.** It mounts the Docker and containerd sockets to name
  containers; read-only mounts do not restrict API calls. It publishes no port, but a
  compromise of that container would mean root on the VM.
- **One notification channel.** Email to one personal Gmail account: no paging, escalation or
  on-call rotation, and the app password is tied to a personal account.
- **Thresholds, not SLOs.** Alerts are fixed thresholds. There is no availability target or
  error budget, and with very little real traffic the error-rate and latency rules rarely
  have data.
- **A few seconds of blindness per deploy.** Each monitoring deploy restarts Prometheus,
  Alertmanager and blackbox_exporter to load new config.
- **History is short and local.** 7 days or 1 GB on the VM's disk; lost if the VM is rebuilt.
- **node_exporter network figures are the container's own,** because it does not use the host
  network (that would put port 9100 on the public interface).
- **Alert rules have no unit tests** (`promtool test rules`); they were tested by causing the
  failures.

## Approach
- Before any monitoring configs were drafted, I decided what signals to track: external availability probes for /healthz and /readyz via Blackbox Exporter, request rates and latency from a prom-client /metrics endpoint inside the app, host resources via node_exporter, and container health via cAdvisor.
- To keep the monitoring stack private without setting up TLS for internal dashboards, I bound Prometheus, Alertmanager, and Grafana strictly to 127.0.0.1 so they are only reachable over an SSH tunnel, and kept the app's /metrics port internal so it is not exposed through Nginx.
- For alerting, I set up email delivery through Alertmanager using a Gmail SMTP app password stored in SSM Parameter Store, with inhibit rules so a single app outage only sends one alert email instead of flooding my inbox. Because Prometheus running on the VM cannot alert if the whole server goes down, I also added a CloudWatch EC2 status-check alarm wired to an SNS email topic, all within the AWS free tier.
- Rather than deploying monitoring by hand, I integrated it into the GitHub Actions pipeline with promtool and amtool config validation checks before deploying via SSM.

## Challenges
- The first monitoring deployment failed in CI, and the pipeline log was cut off because docker pull output filled SSM's 24,000-character limit and hid the real error. Checking the VM directly showed Prometheus had exited with code 129 (SIGHUP) because monitoring.sh sent a reload signal right after container creation before Prometheus had registered its signal handler; switching to docker compose restart and adding --quiet-pull fixed both the crash and the log truncation.
- During my first live outage test (docker stop notes-app-1), AppDown fired on time and inhibited AppNotReady, but no email arrived. AI initially claimed that having no send errors in the log meant Gmail had accepted the email, but checking Alertmanager's own failure metrics showed two failed notification attempts. Digging into the Alertmanager logs, testing port connectivity from the VM, and checking the secret file revealed two causes: the security group egress rules from Task 3 only allowed ports 80 and 443 (blocking outbound SMTP on port 587), and the snap aws CLI wrote an empty 0-byte password file when stdout was redirected directly to disk even though it exited with code 0.
- Fixing the password extraction to read into a variable first with an empty-check, opening outbound TCP 587 rather than raising the IMDS hop limit for SNS (which would have exposed the VM's IAM role to every container), and adding TargetDown{job=notes-app} to the AppDown inhibit rule resolved all three gaps. A second outage test confirmed the full cycle from firing alert to Gmail delivery and recovery notice.

## AI use
- AI (Claude Code) drafted the monitoring stack configs (deploy/monitoring/), the /metrics instrumentation in app/src/metrics.js, the CloudWatch and SNS Terraform resources in infra/alerting.tf, and the CI config validation job, and verified the CloudWatch alarm transition after apply.
- Several AI errors and gaps were caught during local testing and live outage runs, including Express 5 resetting req.baseUrl on route labels, cAdvisor needing /run/containerd/containerd.sock mounted on Docker 29, Grafana reaching about 225 MB of its initial 256 MB memory cap on first start (which AI raised to 320 MB for headroom), SIGHUP killing Prometheus on initial startup, a weak target check in monitoring.sh that would have passed on an empty target list, and the blocked port 587 egress, empty snap CLI redirect, and false claim that Gmail had accepted the email during the first outage test.
- I decided on the monitoring targets, SSH-tunnel-only access, Gmail SMTP alerting, and the port 587 security group fix, created the Gmail app password and SSM SecureString parameter myself, applied the Terraform changes, and ran the live outage and recovery tests on the VM.
