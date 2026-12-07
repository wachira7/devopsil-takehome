# Task 6 — CI/CD pipeline (GitHub Actions → S3 → EC2)

## What was built

| Requirement | How it is met |
|---|---|
| CI/CD pipeline | GitHub Actions, [.github/workflows/ci-cd.yml](../.github/workflows/ci-cd.yml): `test` on every push and PR; `build` and `deploy` on pushes to `main` |
| Deploy to the Task 3 VM | SSM Run Command runs [deploy/deploy.sh](../deploy/deploy.sh) on the EC2 instance; Nginx serves the app at `/app/` |
| Cloud services | **S3** stores every release (image + deploy files) under its commit SHA · **IAM OIDC** gives the pipeline temporary credentials · **SSM Run Command** deploys without SSH · **SSM Parameter Store** holds the database password |

### Flow

```
push to main
  └─ test     npm ci, npm test (no database needed)
  └─ build    docker build → docker save | gzip → s3://<artifacts>/releases/<sha>/
                (image.tar.gz, docker-compose.prod.yml, nginx-site.conf, deploy.sh)
  └─ deploy   ssm send-command → on the VM:
                download the 4 files from S3 → docker load → write .env (password from
                Parameter Store) → docker compose up -d → wait for /readyz
                ├─ ready:     record release, install Nginx config (only if nginx -t passes)
                └─ not ready: roll back to the previous release, fail the job
              smoke test from the runner: http://<ip>/app/healthz and /readyz
```

### Security

| Concern | How it is handled |
|---|---|
| AWS credentials in GitHub | None stored. Jobs get ~1 h credentials through OIDC ([infra/ci.tf](../infra/ci.tf)) |
| Who can assume the deploy role | Only the `main` branch of this repository. The trust policy matches GitHub's immutable subject, which includes the owner and repo IDs, so a re-created repo with the same name does not match |
| What the pipeline can do | Upload to `releases/` in the artifacts bucket, run `AWS-RunShellScript` on this one instance, read command results |
| What the VM can do | Minimal SSM agent permissions, download from `releases/`, read the one password parameter. The managed policy `AmazonSSMManagedInstanceCore` was not used because it allows reading every parameter in the account |
| Inbound access for deploys | None. The SSM agent connects out over HTTPS; SSH stays limited to the operator IP |
| Database password | SSM SecureString, created by hand (not in Git or Terraform state), written on the VM to a root-only `.env` |
| Supply chain | Third-party actions pinned to full commit SHAs |
| Exposure of the app | Container port bound to `127.0.0.1:3000`; only Nginx (port 80) is public; Postgres has no published port |

## How to run / verify

One-time setup:

```bash
cd infra
terraform apply                       # artifacts bucket, OIDC provider, deploy role, VM permissions

aws ssm put-parameter --profile devopsil --region us-east-1 \
  --name /devopsil/db_password --type SecureString \
  --value "$(openssl rand -base64 24 | tr -d '/+=')"

gh variable set AWS_DEPLOY_ROLE_ARN --body "$(terraform output -raw github_deploy_role_arn)"
gh variable set ARTIFACTS_BUCKET   --body "$(terraform output -raw artifacts_bucket)"
gh variable set INSTANCE_ID        --body "$(terraform output -raw instance_id)"
gh variable set PUBLIC_IP          --body "$(terraform output -raw public_ip)"
```

The OIDC subject differs per repository. Check it before applying:

```bash
gh api repos/<owner>/<repo>/actions/oidc/customization/sub --jq .sub_claim_prefix
```

Deploy and check:

```bash
git push                              # or: Actions tab → CI/CD → Run workflow
gh run watch

IP=98.85.1.229
curl -s http://$IP/app/readyz                                          # {"status":"ready"}
curl -s -X POST -H 'Content-Type: application/json' \
  -d '{"title":"hello","body":"from curl"}' http://$IP/app/notes        # 201
curl -s http://$IP/app/notes
curl -s -o /dev/null -w "%{http_code}\n" http://$IP/                   # 200, landing page still at /
```

## Verified

- **2026-12-07:** run `47909096089` green (test 15 s, build 15 s, image 61 MB, deploy 42 s).
  From outside: `/` 200, `/app` → `/app/`, `/app/readyz` ready, create/list/delete through
  `/app/notes`, port 3000 unreachable.
- **2026-12-08, rollback test:** a fake release that never serves port 3000 was deployed by
  hand on the VM. After 60 s of failed readiness checks the script rolled back to the previous
  release (healthy 5 s later) and exited with code 1. Downtime about 72 s.
- **2026-12-08:** run `47926704591` green; app ready 2 s after start.

## Screenshots

Pipeline run, all three jobs green:

![Pipeline run](screenshots/task6-pipeline-run.png)

The app served through Nginx at `/app/` from the Elastic IP:

![App in the browser](screenshots/task6-app-browser.png)

Rollback test, part 1: restoring the live release after the interrupted first attempt, then
deploying the fake "broken" release (the `curl` lines are the readiness check failing):

![Rollback test start](screenshots/task6-rollback-start.png)

Rollback test, part 2: after 60 s the script rolls back to `b2a708e`, which is healthy 5 s
later; exit code 1, `current` still points at the good release, then cleanup:

![Rollback test end](screenshots/task6-rollback-end.png)

## Known limits

- A deploy causes a few seconds of downtime: the old container stops before the new one is
  checked. A failed release that has to be rolled back means about a minute. Zero downtime
  would need blue/green (two app containers behind Nginx).
- The rollback only works if `deploy.sh` runs to the end. An interrupted deploy leaves the new
  release running (seen during the rollback test).
- One environment only (no staging), and no approval step before production.

## Approach
- Rather than storing long-lived AWS access keys in GitHub Secrets, I decided to use GitHub OIDC (`infra/ci.tf`) so the pipeline gets temporary credentials scoped only to the main branch of this repository.
- Instead of opening inbound SSH to GitHub runners or setting up a container registry, the workflow builds the Docker image in CI, saves it to S3 under the commit SHA along with the deploy files, and triggers AWS SSM Run Command over outbound HTTPS to deploy on the VM.
- I kept the database password in SSM Parameter Store as a SecureString created by hand so it never touches Git or Terraform state. On the VM, I used a small custom SSM policy instead of `AmazonSSMManagedInstanceCore` so the server can only read that single password parameter, and `deploy.sh` checks `/readyz` before reloading Nginx or rolling back to the previous release.

## Challenges
- The first pipeline run failed on `sts:AssumeRoleWithWebIdentity` because the AI-generated trust policy used the old subject format (`repo:wachira7/devopsil-takehome:ref:refs/heads/main`), while GitHub issues immutable subjects containing the owner and repo IDs. Checking CloudTrail and the GitHub OIDC API showed the mismatch, and updating the trust policy fixed it while making the role safer against repo name reuse.
- The second run failed at deploy with AccessDenied on `s3:ListBucket` because `aws s3 cp --recursive` lists the bucket prefix first, and the VM role only allows `s3:GetObject`. Instead of widening the IAM permissions, we updated `.github/workflows/ci-cd.yml` so the SSM command downloads the four release files individually by name.
- While testing a broken busybox release by hand on the VM, I pressed Ctrl-C at around 52 seconds on my first try, which stopped `deploy.sh` before the 60-second timeout and left the broken container running until I redeployed the good release. Letting the full 60-second `/readyz` wait finish on the second try rolled back automatically after about 72 seconds of downtime and exited with code 1 to fail the job, after which AI quieted the 30 noisy curl errors in the wait loop into one status line.

## AI use
- AI (Claude Code) drafted `infra/artifacts.tf`, `infra/ci.tf`, the deploy policy in `infra/iam.tf`, the `deploy/` files (`docker-compose.prod.yml`, `nginx-site.conf`, `deploy.sh`), and `.github/workflows/ci-cd.yml`. It also caught before writing that `fetch('/notes')` needed to be relative to work under `/app/`, and quieted the noisy curl output in `deploy.sh` after the rollback test.
- Two AI mistakes showed up during the first two pipeline runs: the legacy OIDC subject format in `ci.tf` and `aws s3 cp --recursive` needing `ListBucket` in `ci-cd.yml`. Both were fixed before the third run passed.
- I decided on the OIDC, S3 release bundle, SSM deploy, and `/app/` subpath setup, ran `terraform apply`, created the SSM parameter, set the four GitHub variables, restarted the SSM agent, and verified the live pipeline and rollback behavior myself.
