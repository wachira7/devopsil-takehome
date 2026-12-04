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

- Instead of creating the VM by hand, I defined the infrastructure in Terraform so the setup is repeatable, reviewable in code, and can be torn down with one destroy command—plus it allowed me to deliver Tasks 3 and 5 together cleanly.
- Restricted SSH access to my own IP address using a `/32` CIDR block, backed by a variable validation that blocks `0.0.0.0/0` so port 22 can never be accidentally opened to the public internet. Inside the VM, password login is disabled and there is no root login—only key-based authentication works, which stops automated brute force attacks.
- Using both an AWS security group and host-level `ufw` gives the server defence in depth. The security group drops traffic before the VM ever sees it at the network edge, while `ufw` is a second layer if the security group is misconfigured or gets loosened later.
- cloud-init automates server bootstrapping on first boot only. It updates and installs required packages, sets up the Nginx landing page, configures a swap file, and installs Docker ready for Task 6 so the instance boots up completely configured without manual SSH steps.
- Static IP: I attached an Elastic IP so the public address survives stop and start cycles instead of changing every time the instance restarts. Inside the VPC, the VM keeps its private `10.0.1.119` IP for internal routing while mapping to the public `98.85.1.229` Elastic IP externally.
- I chose `t3.micro` over `t3.small` to keep cost low, and the cloud-init script (written by AI) sets up a swap file to reduce the risk of out-of-memory kills when running the app container and, later, the Task 7 monitoring stack. On the AWS account side, I created a dedicated IAM user (`devopsil-admin`) instead of reusing `terraform-exe` so this project has isolated credentials (in a production setup, I would also scope those permissions down to least privilege rather than using `AdministratorAccess`).

## Challenges

- Setting up a brand-new, isolated IAM user specifically for this project instead of reusing old credentials was a new workflow for me, and a good practical habit for keeping projects separated.
- Frozen SSH terminal: My local SSH terminal stopped echoing what I typed and looked completely frozen even though the server was healthy. Opening a new terminal window and reconnecting fixed it immediately.
- Weird status values (`-273.1 C` / 1970): Seeing `-273.1 C` and a 1970 date in the system output threw me off at first because I thought something was broken on the VM. Once it was explained, I understood that `-273.1 C` just means a virtual machine has no physical temperature sensor, and 1970 appeared because cloud-init recorded the time before the VM's clock had synced, so it counted from the Unix epoch.

## AI use

- AI wrote the initial Terraform configuration files and the cloud-init bootstrap script.
- I chose `t3.micro` for cost efficiency, deactivated the root access key that was last used 289 days ago for an `sts` call only, and created a separate dedicated IAM user for this project. AI added a 2G swap file in cloud-init to make up for the 1 GB RAM.
- I personally tested the live site in the browser, verified SSH key-only login, checked `ufw` and `sshd` rules on the VM, and confirmed the resources in the AWS Console and took screenshots.
