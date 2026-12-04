# Task 3 — Cloud VM (AWS EC2)

## What was built

The VM is defined in Terraform (see [Task 5](task5-iac.md)) and configured on first boot by
[infra/cloud-init.yaml](../infra/cloud-init.yaml).

| Requirement | How it is met |
|---|---|
| Linux OS | Ubuntu 24.04 LTS, AMI looked up from Canonical's public SSM parameter |
| SSH access | Key-only (`ed25519`), password and root login disabled in `sshd_config.d` |
| Security group | SSH (22) from one operator IP, HTTP (80) from anywhere, egress 80/443 only |
| User data / cloud-init | Installs packages, writes config + landing page, enables firewall, adds swap |
| Static IP | Elastic IP attached to the instance |
| Web server | Nginx with a custom landing page, version hidden (`server_tokens off`) |
| Firewall for HTTP | Security group **and** `ufw` on the host (defence in depth) |
| Extra hardening | IMDSv2 required, encrypted gp3 root volume |

## How to run / verify

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars   # set ssh_allowed_cidr to <your-ip>/32
terraform init
terraform plan -out=tfplan
terraform apply tfplan                          # prints public_ip, website_url, ssh_command
```

```bash
IP=$(terraform output -raw public_ip)

curl -I http://$IP                              # 200, "Server: nginx" (no version)
ssh ubuntu@$IP                                  # key login works

# On the instance
cloud-init status --long                        # status: done
sudo tail /var/log/cloud-init-output.log
sudo ufw status verbose                         # deny incoming; allow 22, 80
sudo sshd -T | grep -E '^(passwordauthentication|permitrootlogin) '   # both "no"
curl -s -o /dev/null -w '%{http_code}\n' http://169.254.169.254/latest/meta-data/  # 401 = IMDSv2 enforced

# From the laptop: password login and other ports are refused
ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password ubuntu@$IP   # Permission denied (publickey)
```

If your public IP changes (common on home/mobile connections), update `ssh_allowed_cidr`
in `terraform.tfvars` and run `terraform apply`; only the SSH rule is updated.

## Verified (2026-12-04)

HTTP 200 with custom page · key SSH OK · password SSH refused · ufw active (22, 80) ·
ports 3000/5432 closed from the internet · IMDSv1 returns 401 · cloud-init done in 53 s ·
909 MB RAM + 2 GB swap.

## Screenshots

Landing page served by Nginx from the Elastic IP:

![Landing page](screenshots/task3-landing-page.png)

Security group inbound rules (SSH from one /32 operator IP, HTTP from anywhere; IP partly hidden):

![Security group](screenshots/task3-security-group.png)

On the instance: cloud-init finished without errors, ufw active, SSH hardening in effect:

![SSH checks](screenshots/task3-ssh-checks.png)

## Approach

_TODO_

## Challenges

_TODO_

## AI use

_TODO_
