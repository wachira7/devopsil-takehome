# AI reflection

## 1. What did you use AI for across the tasks? (per task)

- Task 1 (Git, app scaffolding & database schema): AI drafted the initial Google Sheet project plan (which I edited), scaffolded the Express application (src/, db/, public/), generated the single-table Postgres schema and unit tests (which I reviewed), and helped reason through how Postgres sequences increment forward without reusing deleted IDs.
- Task 2 (Containerisation): AI drafted the multi-stage Dockerfile, .dockerignore, and docker-compose.yml setup for running the app and Postgres locally.
- Tasks 3 & 5 (Cloud VM & Terraform IaC): AI wrote the .tf infrastructure files (vpc, security, compute) and the cloud-init.yaml bootstrap script, and later added lifecycle { ignore_changes = [ami] } to prevent future Ubuntu AMI releases from replacing the running VM.
- Task 4 (Cloud storage): AI drafted infra/storage.tf and infra/iam.tf for the private S3 bucket and read-only EC2 instance role, flagged that leaving cloud-init.yaml untouched would avoid rebuilding the VM, and provided the AWS CLI and curl verification commands.
- Task 6 (CI/CD pipeline): AI drafted infra/artifacts.tf, infra/ci.tf (GitHub OIDC provider and deploy role), the deploy/ scripts (docker-compose.prod.yml, nginx-site.conf, deploy.sh), and .github/workflows/ci-cd.yml.
- Task 7 (Monitoring & incident response): AI drafted app/src/metrics.js (prom-client), the deploy/monitoring/ stack (Prometheus, Alertmanager, Grafana, node_exporter, cAdvisor, blackbox_exporter), infra/alerting.tf (CloudWatch alarm + SNS), and the CI config validation checks.

## 2. Which tools did you use, and how did the workflow actually run?

- I used Claude Code inside VS Code as my primary coding and infrastructure assistant, alongside a Google Sheet to track task progress and NOTES.md as a running log of every decision, command output, verification step, and mistake.
- I did not use a spec-driven framework (such as Superpowers, GSD, Spec Kit, OpenSpec, or BMAD). Instead, I structured the work task by task using the Google Sheet tracker and NOTES.md: I set the design goals and constraints first (such as choosing t3.micro, deciding what signals to monitor, or deciding on keyless OIDC before any files were written), let Claude Code draft the code or Terraform files, and then ran or watched each verification check and reviewed the output—running terraform plan and apply, setting secrets in SSM, and executing the live outage and rollback drills myself while AI ran local test suites and SSM diagnostics.

## 3. One example where an AI suggestion improved your work. What did you prompt it with?

- When setting up Task 6 so the EC2 instance could receive deployments via AWS SSM Run Command and read the database password from Parameter Store, I prompted Claude Code to configure the IAM permissions needed for the VM to run SSM commands and fetch /devopsil/db_password securely without hardcoding secrets.
- Instead of attaching AWS's standard AmazonSSMManagedInstanceCore managed policy, AI pointed out that the managed policy grants ssm:GetParameter on every parameter in the AWS account—which would have exposed parameters from another project (FlixVideo) in the same account—and drafted a minimal custom IAM policy restricted strictly to the exact parameter ARNs this project needed.

## 4. One example where AI output was wrong, incomplete or subtly unsafe, and how you caught it?

- During the first live outage test in Task 7 (docker stop notes-app-1), AppDown fired on schedule, but no alert email arrived in Gmail. AI initially looked at the top of the Alertmanager logs, saw no send errors, and claimed that meant Gmail had accepted the email.
- I caught that this was wrong because no email ever arrived in my inbox, and checking Alertmanager's own internal metrics (127.0.0.1:9093/metrics) showed alertmanager_notification_requests_failed_total{integration="email"} = 2. Digging deeper into the truncated retry logs, testing TCP connectivity from the VM, and inspecting /opt/monitoring/secrets/ revealed two separate bugs in the AI-generated setup: the Task 3 security group blocked outbound SMTP on port 587, and the snap aws CLI wrote an empty 0-byte password file when stdout was redirected directly to disk while still exiting with code 0.

## 5. Two decisions you made without AI, and why you trusted your own judgment?

1. Choosing t3.micro over t3.small and creating an isolated IAM user (devopsil-admin) instead of reusing terraform-exe: I made both calls myself before writing any Terraform code. For a short-lived take-home project running a lightweight Node app, t3.micro with swap kept AWS costs minimal while staying within free-tier/low-cost bounds, and creating a separate IAM user kept this project's credentials completely isolated from my existing FlixVideo setup.
2. Deleting the old root access key in the AWS Console: While setting up IAM access for this project, I noticed an existing root user access key left over from an earlier project (FlixVideo), checked its "Last used" date in the console to confirm nothing was relying on it, and deactivated/deleted it myself—because keeping active programmatic root keys violates basic AWS account security even if a take-home brief doesn't ask for it.

## 6. One part of the code, configuration or infrastructure you would struggle to defend, and why?

- (PromQL queries & Grafana provisioning JSON): While I understand what each of the 9 alert rules checks and why the thresholds were chosen, I would struggle to write complex PromQL expressions (such as histogram_quantile bucket rate aggregations or changes(container_start_time_seconds[15m])) or Grafana's multi-hundred-line dashboard JSON from scratch without AI assistance.
- (cAdvisor mounting the Docker and containerd sockets): Even though it is documented under Known Limits, cAdvisor mounts /var/run/docker.sock and /run/containerd/containerd.sock to read container names, which is effectively root-equivalent on the host—if pressed in a strict security review on how to collect container metrics without granting root-level socket access, I would need to research rootless alternatives rather than defend keeping it as-is in production.
