# Incident response procedures

## Part 1: General Incident Process

1. **Detect:** Alerts arrive by email from Alertmanager (or AWS SNS if the EC2 instance itself fails). Open an SSH tunnel (`ssh -L 3001:127.0.0.1:3001 -L 9090:127.0.0.1:9090 -L 9093:127.0.0.1:9093 ubuntu@98.85.1.229`) to inspect Grafana (http://localhost:3001), Prometheus (http://localhost:9090/alerts), and Alertmanager (http://localhost:9093).
2. **Assess severity:**
   - **Critical** (AppDown, AppNotReady, devopsil-web-status-check-failed): Users are affected right now. Drop other work and restore service first.
   - **Warning** (TargetDown, HighErrorRate, HighLatency, DiskSpaceLow, MemoryLow, HighCPU, ContainerRestarting): Service is degraded, approaching a resource or cost limit, or monitoring has a blind spot. Investigate before it becomes an outage.
   - **Noise vs. real incident:** Check whether an alert is expected during an active deploy or planned maintenance. If performing maintenance, create a temporary silence in Alertmanager (Silences → New Silence) rather than ignoring emails.
3. **Communicate:** This is a solo-operated service, so no external status page or team escalation is required. Log start time, actions taken, and recovery timestamps in NOTES.md as you work.
4. **Mitigate first:** Restore user-facing availability before digging into root cause—restart a stopped container, roll back a bad release, or free disk space before inspecting logs in detail.
5. **Resolve and verify:** Never assume a command succeeded just because it exited 0. Confirm `/app/healthz` and `/app/readyz` return 200, check that Prometheus probes show 1, and verify the [RESOLVED] email arrives within 5 minutes.
6. **Review:** After any critical outage or surprise failure, write a short blameless postmortem covering what happened, what went well, what failed, and what change prevents a repeat.

## Part 2: Alert Runbooks

### AppDown

**What it means:** Blackbox Exporter failed its HTTP probe against `/app/healthz` through Nginx for more than 1 minute (severity: critical).

**Impact on users:** Complete outage—users get 502 Bad Gateway or connection errors on `/app/`.

**Check first:**

1. SSH into the VM and check container states: `docker ps -a`
2. Check if Nginx is running: `sudo systemctl status nginx`
3. Check recent app logs: `docker logs --tail 50 notes-app-1`

**Fix / mitigate:**

4. If `notes-app-1` is Exited, start it: `docker start notes-app-1`
5. If Nginx is stopped or broken, test and reload it: `sudo nginx -t && sudo systemctl reload nginx`
6. If the container crashes immediately after a recent deploy, check the current and previous release SHAs (`cat /opt/notes/current` and `ls -t /opt/notes/releases`) and roll back: `sudo bash /opt/notes/releases/<previous-sha>/deploy.sh <previous-sha> us-east-1 /devopsil/db_password`

**If that doesn't work:** Check host memory and disk (`free -h`, `df -h`) in case the OOM killer or a full disk is stopping containers, or check the EC2 console if SSH itself times out.

**Confirm it's resolved:** Run `curl -s http://127.0.0.1/app/readyz` (expect `{"status":"ready"}`), confirm `probe_success` is 1 in Prometheus, and verify the [RESOLVED] email arrives.

### AppNotReady

**What it means:** `/app/healthz` is answering, but `/readyz` returned 503 for more than 2 minutes because the app cannot reach Postgres (severity: critical). Note: Alertmanager inhibits this alert automatically when AppDown is firing.

**Impact on users:** The UI may load, but creating, listing, or deleting notes fails with 500 errors.

**Check first:**

1. Check both app and database containers: `docker ps -a`
2. Check database logs: `docker logs --tail 50 notes-db-1`
3. Test readiness directly on the VM: `curl -i http://127.0.0.1:3000/readyz`

**Fix / mitigate:**

4. If `notes-db-1` is stopped or unhealthy, restart it: `docker restart notes-db-1`
5. Wait a few seconds for the app's connection pool to reconnect automatically; if `/readyz` still fails after Postgres is healthy, restart the app container: `docker restart notes-app-1`

**If that doesn't work:** Verify `/opt/notes/.env` exists, is non-empty, and matches `/devopsil/db_password` in AWS SSM Parameter Store.

**Confirm it's resolved:** `curl -s http://127.0.0.1:3000/readyz` returns `{"status":"ready"}` and AppNotReady clears in Alertmanager.

### TargetDown

**What it means:** Prometheus could not scrape one of its targets (`up == 0`) for 5 minutes (severity: warning). Note: `TargetDown{job="notes-app"}` is inhibited when AppDown is firing.

**Impact on users:** Part of the monitoring stack is blind and its alerts cannot fire while the target is down (no direct user outage unless notes-app is also down).

**Check first:**

1. Open http://127.0.0.1:9090/targets over your SSH tunnel to see which target is DOWN and read its scrape error.
2. Check if that container is running: `docker ps -a`
3. Check container logs: `docker logs --tail 50 <target-container>`

**Fix / mitigate:**

4. Restart the stopped monitoring container: `docker compose -f /opt/monitoring/docker-compose.yml up -d`
5. If notes-app metrics on port 9464 are unreachable, restart `notes-app-1`.

**If that doesn't work:** Validate Prometheus config inside the container (`docker exec monitoring-prometheus-1 promtool check config /etc/prometheus/prometheus.yml`) and check Docker network connectivity between Prometheus and the target container.

**Confirm it's resolved:** http://127.0.0.1:9090/targets shows 8/8 targets UP and the alert clears.

### HighErrorRate

**What it means:** More than 5% of non-health user requests to notes-app returned 5xx errors over a 5-minute window, sustained for 2 minutes (severity: warning).

**Impact on users:** Users experience failed API requests when loading, creating, or deleting notes.

**Check first:**

1. Check recent application error logs: `docker logs --tail 100 notes-app-1`
2. Check Grafana's request status breakdown (http://localhost:3001), or query Prometheus at http://localhost:9090 with `sum by (route) (rate(http_requests_total{status=~"5.."}[5m]))` to see which route is failing.
3. Check Postgres health: `docker exec notes-db-1 pg_isready`

**Fix / mitigate:**

4. If errors started right after a deploy, check `cat /opt/notes/current` and `ls -t /opt/notes/releases` and roll back: `sudo bash /opt/notes/releases/<previous-sha>/deploy.sh <previous-sha> us-east-1 /devopsil/db_password`
5. If database connections are stuck or exhausted, restart the app container: `docker restart notes-app-1`

**If that doesn't work:** Check disk space (`df -h`) and memory (`free -h`)—a full disk causes Postgres writes to fail with 500 errors.

**Confirm it's resolved:** Run a test request (`curl -s http://127.0.0.1:3000/notes`), watch the 5xx rate drop below 5% in Grafana, and wait for the [RESOLVED] email.

### HighLatency

**What it means:** The 95th percentile request latency (p95) for non-health requests exceeded 1 second for 10 minutes (severity: warning).

**Impact on users:** The slowest 5% of requests take over 1 second, making the app feel sluggish and risking timeouts if latency climbs further.

**Check first:**

1. Check CPU, memory, and swap usage on the VM: `top -bn1 | head -n 15` and `free -h`
2. Check if swap is thrashing (`vmstat 1 5` — watch the `si`/`so` columns).
3. Check Grafana (http://localhost:3001) to see if high latency correlates with a traffic spike or a specific route.

**Fix / mitigate:**

4. If memory pressure and swap thrashing are slowing down the t3.micro, check `docker stats --no-stream` and restart any bloated monitoring or app container.
5. If traffic spiked unexpectedly, check Nginx access logs (`/var/log/nginx/access.log`) for abusive polling or bots and block/rate-limit if needed.

**If that doesn't work:** Upgrade the instance size from t3.micro to t3.small in Terraform if workload demand has permanently outgrown 1 GB RAM.

**Confirm it's resolved:** p95 latency in Grafana stays below 1s for 10 minutes and the alert resolves.

### DiskSpaceLow

**What it means:** Available space on the root filesystem (`/`) dropped below 15% for 5 minutes (severity: warning).

**Impact on users:** No immediate impact, but if disk hits 100%, Postgres writes, Docker logs, and new deployments will fail.

**Check first:**

1. Check overall disk usage: `df -h /`
2. Check Docker image, container, and cache usage: `docker system df`
3. Check release directories and `/var/log` usage: `sudo du -sh /opt/notes/releases/* /var/log/*`

**Fix / mitigate:**

4. Remove only untagged leftover Docker images (do not use `-a`, which deletes the previous notes-api images kept for automatic rollback): `docker image prune -f`
5. Remove old release folders in `/opt/notes/releases/` while keeping the active release and the immediate previous release for rollback.
6. Vacuum old systemd journal logs if needed: `sudo journalctl --vacuum-time=7d`

**If that doesn't work:** Check `/var/log/nginx/` for oversized logs or expand the EBS volume size in Terraform (`infra/compute.tf`).

**Confirm it's resolved:** `df -h /` shows more than 15% free space and DiskSpaceLow clears in Prometheus.

### MemoryLow

**What it means:** Available memory (MemAvailable, including reclaimable page cache) stayed below 10% on the 1 GB VM for 10 minutes (severity: warning).

**Impact on users:** Heavy swap usage slows down responses; if RAM and swap both fill up, the Linux OOM killer will terminate containers.

**Check first:**

1. Check RAM and swap usage: `free -h`
2. Check per-container memory usage against caps: `docker stats --no-stream`
3. Check kernel logs for recent OOM kills: `sudo dmesg -T | grep -i oom`

**Fix / mitigate:**

4. Identify which container has grown abnormally large (`docker stats --no-stream`) and restart it (`docker restart <container>`).
5. Verify the swapfile is active (`swapon --show`).

**If that doesn't work:** Lower non-critical container memory limits in `deploy/monitoring/docker-compose.yml` or upgrade the EC2 instance to t3.small.

**Confirm it's resolved:** `free -h` shows more than 10% available memory for 10 minutes and the alert resolves.

### HighCPU

**What it means:** CPU usage stayed above 90% for 15 minutes (severity: warning). Because the VM runs in t3 unlimited credit mode (AWS's default), sustained high CPU does not throttle the VM; instead, extra CPU credits are billed at roughly $0.05 per vCPU-hour.

**Impact on users:** No immediate user-facing slowdown, but unexpected AWS charges accumulate if a runaway process is left running.

**Check first:**

1. Check which process is consuming CPU: `top -bn1 | head -n 15`
2. Check per-container CPU usage: `docker stats --no-stream`
3. Check Nginx access logs for a sudden traffic surge: `tail -n 50 /var/log/nginx/access.log`

**Fix / mitigate:**

4. If a single container is stuck in a CPU loop, restart it: `docker restart <container>`
5. If an external scraper or flood is hitting `/app/`, block the source IP temporarily via ufw or Nginx.

**If that doesn't work:** Upgrade from t3.micro to t3.small in Terraform if baseline CPU demand has permanently increased.

**Confirm it's resolved:** CPU utilization drops below 90% in Grafana and stays there for 15 minutes.

### ContainerRestarting

**What it means:** A container restarted more than twice within 15 minutes (severity: warning), catching crash loops hidden by `restart: unless-stopped`.

**Impact on users:** Intermittent errors or brief outages every time the container crashes and restarts.

**Check first:**

1. Find which container is restarting and check its exit code: `docker ps -a`
2. Read the crash logs from the container: `docker logs --tail 100 <container>`
3. Inspect container exit details and OOM status: `docker inspect <container> --format '{{.State.ExitCode}} {{.State.OOMKilled}}'`

**Fix / mitigate:**

4. If `OOMKilled` is true, increase the container's memory cap in Compose (as done when raising Grafana from 256 MB to 320 MB) or free host RAM.
5. If a bad config or missing env var caused the crash loop, fix the config/SSM parameter or roll back to the previous release.

**If that doesn't work:** Stop the failing non-critical container temporarily (`docker stop <container>`) so it stops consuming CPU/RAM while you debug locally.

**Confirm it's resolved:** `docker ps` shows steady uptime with no new restarts for 15 minutes.

### EC2 StatusCheckFailed (devopsil-web-status-check-failed)

**What it means:** AWS CloudWatch alarm `devopsil-web-status-check-failed` triggered because `AWS/EC2 StatusCheckFailed` failed (or reported no data) for 2 minutes. This is the only alert that fires when the VM itself is down.

**Impact on users:** Complete outage—both the landing page (`/`) and `/app/` are unreachable.

**Check first:**

1. Open the AWS EC2 Console → Instances and check the Status checks tab (System status check vs. Instance status check).
2. Test if HTTP responds at all: `curl -I --max-time 5 http://98.85.1.229/app/healthz`

**Fix / mitigate:**

3. If Instance status check failed (OS hung or out of memory), reboot the instance from the EC2 Console (Instance state → Reboot instance).
4. If System status check failed (underlying AWS hardware problem), stop and start the instance (Instance state → Stop, wait until stopped, then Start). Because the VM uses an Elastic IP (98.85.1.229), its public IP will not change.

**If that doesn't work:** Re-provision a fresh VM cleanly with Terraform (`terraform apply -replace=aws_instance.web`), update the GitHub variable `INSTANCE_ID` (`gh variable set INSTANCE_ID --body "$(terraform output -raw instance_id)"`), and re-run the latest GitHub Actions deploy workflow.

**Confirm it's resolved:** Both EC2 status checks show 2/2 checks passed, the CloudWatch alarm returns to OK, and http://98.85.1.229/app/readyz returns `{"status":"ready"}`.

## Part 3: Worked Incident Report (Postmortem)

### Incident: Alertmanager Silent Email Failure During Live Outage Test (2026-12-09)

- **Summary:** During a planned live outage drill (`docker stop notes-app-1`), Prometheus and Alertmanager detected the outage and suppressed duplicate alerts as designed, but Alertmanager failed to send the notification email to Gmail. Two independent configuration gaps—blocked outbound TCP port 587 in the security group and an empty 0-byte SMTP password file written by the snap aws CLI—prevented delivery until diagnosed and fixed.
- **Timeline (EAT):**
  - **00:17** — Stopped `notes-app-1` on the VM to simulate an application crash.
  - **00:17:49** — Blackbox probes failed within ~15 s; AppDown entered pending state.
  - **00:18:50** — AppDown transitioned to firing (after 1 m threshold); AppNotReady fired at 2 m and was suppressed by the inhibit rule.
  - **00:20** — No email arrived. Initial log inspection showed no obvious error line, but checking Alertmanager's metrics (`127.0.0.1:9093/metrics`) revealed `alertmanager_notification_requests_failed_total{integration="email"} = 2`.
  - **00:22–00:28** — Alertmanager retry logs truncated at `establish connection to server: dial t…`, and a TCP connectivity test from the VM confirmed outbound port 587 was blocked (by Task 3 egress rules allowing only ports 80 and 443). Inspecting `/opt/monitoring/secrets/` also revealed a 0-byte SMTP password file because `snap aws ssm get-parameter ... > file` exited 0 without writing stdout to disk. Also noticed `TargetDown{job="notes-app"}` was not yet inhibited under AppDown.
  - **00:29–00:51** — Opened outbound TCP 587 in `infra/security.tf` (instead of raising IMDS hop limits for SNS, which would have exposed the VM IAM role to all containers), updated `monitoring.sh` to read the secret into a shell variable with a `[ -n "$smtp_password" ]` check before writing, and added `TargetDown{job="notes-app"}` to the AppDown inhibit rule (commit `5c84dee`, pipeline run `48169471315`).
  - **00:52–01:09** — Re-ran the outage drill: AppDown fired at 00:54:19, the [FIRING:1] AppDown email arrived in Gmail at 00:54, `TargetDown{job="notes-app"}` fired at 00:59 and was suppressed (keeping email count at 1), and starting the app at 01:08 produced the [RESOLVED] email at 01:09.
- **Impact:** Zero user impact (detected during a controlled drill), but a real production outage prior to the fix would have generated zero email notifications.
- **Root Cause:**
  1. The EC2 security group restricted outbound traffic to ports 80 and 443, blocking STARTTLS connections to `smtp.gmail.com:587` (missed in local testing because the development laptop had no egress filter).
  2. The snap-packaged AWS CLI silently produced an empty file when redirecting stdout directly (`> file`) while still returning exit code 0.
- **What Went Well:**
  - Detection speed was fast (~15 s probe failure, 1 m to AppDown firing).
  - Inhibition rules worked as designed, keeping a multi-symptom outage down to a single email.
  - Alertmanager's internal Prometheus metrics (`alertmanager_notification_requests_failed_total`) immediately exposed the silent delivery failure.
- **What Went Badly:**
  - Relying on exit code 0 when writing the secret file allowed a 0-byte credential file to pass deployment unnoticed.
  - Assuming "no error in the initial log lines" meant email delivery succeeded delayed diagnosis until checking Alertmanager's metrics counter.
- **Follow-Up Actions:**
  1. Added explicit non-empty checks (`[ -n "$smtp_password" ]`) in `monitoring.sh` so deployments fail fast if any secret parameter resolves empty before writing to disk.
  2. Added outbound TCP 587 to the EC2 security group in `infra/security.tf`.
  3. Added `TargetDown{job="notes-app"}` to the AppDown inhibit rule so a single app crash never sends two separate alerts.
