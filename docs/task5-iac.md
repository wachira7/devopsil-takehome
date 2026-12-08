# Task 5 — Infrastructure as Code (Terraform)

## Resources

All in [infra/](../infra/). Task 5 itself is 13 resources (network, security, compute). The
same configuration later grew to 38, adding the storage for [Task 4](task4-storage.md), the
pipeline access for [Task 6](task6-cicd.md) and the alerting for [Task 7](task7-monitoring.md):

| File | Resources | Task |
|---|---|---|
| [versions.tf](../infra/versions.tf) | AWS provider `~> 6.0`, default tags on everything | 5 |
| [variables.tf](../infra/variables.tf) | Inputs; `ssh_allowed_cidr` validated (never `0.0.0.0/0`), `alert_email` validated | 5, 6, 7 |
| [network.tf](../infra/network.tf) | VPC `10.0.0.0/16`, public subnet `10.0.1.0/24`, internet gateway, route table + association | 5 |
| [security.tf](../infra/security.tf) | Security group + 2 ingress / 3 egress rules (SMTP submission out added for alert email) | 5, 7 |
| [compute.tf](../infra/compute.tf) | Key pair, EC2 instance (with instance profile), Elastic IP | 5 |
| [storage.tf](../infra/storage.tf) | Files bucket + public access block, ownership controls, encryption, versioning, lifecycle, TLS-only policy | 4 |
| [iam.tf](../infra/iam.tf) | Instance role, instance profile, read-only files policy, deploy-target policy (SSM agent, releases, DB password, alerting parameters) | 4, 6, 7 |
| [artifacts.tf](../infra/artifacts.tf) | Artifacts bucket + public access block, ownership controls, encryption, lifecycle, TLS-only policy | 6 |
| [ci.tf](../infra/ci.tf) | GitHub OIDC provider, deploy role + policy | 6 |
| [alerting.tf](../infra/alerting.tf) | SNS topic + email subscription, CloudWatch status-check alarm, alert-email SSM parameter | 7 |
| [outputs.tf](../infra/outputs.tf) | IP, URL, SSH command, instance ID, bucket names, deploy role ARN | 4, 5, 6 |

## Screenshot

VPC resource map: subnet → `devopsil-public-rt` → internet gateway. The second route table
(`rtb-0d28…`) is the VPC's main route table, created automatically by AWS. It has only the
local route and no subnets, so any subnet added later without an explicit association is
private by default.

![VPC resource map](screenshots/task5-vpc-resource-map.png)

## Dependencies

Most ordering is implicit: Terraform builds the graph from references
(e.g. subnet → `aws_vpc.main.id`, instance → subnet + security group + key pair).
These dependencies are not visible through references, so they are explicit:

- `aws_instance.web` `depends_on` the route table association, so the subnet has a route
  to the internet before first boot (cloud-init needs it to download packages).
- `aws_eip.web` `depends_on` the internet gateway (an Elastic IP in a VPC needs one).
- Each bucket policy `depends_on` its public access block, so a bucket never has a policy
  before it is locked down (Tasks 4 and 6).
- The files bucket's lifecycle rule `depends_on` versioning, because rules for old versions
  need versioning switched on first (Task 4).

Changes made after the first deploy were checked in the plan to be in place, not
replacements: attaching the instance profile and updating the SSH rule both kept the same
instance and Elastic IP.

```bash
terraform graph | dot -Tpng > graph.png        # visualise (needs graphviz)
```

## How to run

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars   # set ssh_allowed_cidr
terraform init                                 # downloads provider (versions locked in .terraform.lock.hcl)
terraform fmt -check && terraform validate
terraform plan -out=tfplan                     # review: 38 to add on a fresh account
terraform apply tfplan
terraform destroy                              # removes all 38 resources (buckets use force_destroy)
```

## State

Local `terraform.tfstate`, gitignored (along with `*.tfvars` and plan files). Suitable for one
operator and a short-lived environment. For a team, state would go in an S3 backend with
locking so two people cannot apply at once.

## Approach

- I used Terraform because I had used it before (FlixVideo), and its declarative syntax lets me describe the exact end state that was required.
  Running plan before apply also gives me a safe preview of every change before touching real AWS resources.
- I kept the VPC simple with one public subnet and no NAT gateway. A NAT gateway costs about $32 a month and is not needed for one VM that is
  sitting in a public subnet with a public IP, since it routes traffic straight through the Internet Gateway.
- I kept the Terraform state file local and gitignored because this is a one person, short-lived project where remote state overhead isn't
  necessary. In a real team, we would use an S3 backend with locking (such as DynamoDB or S3 native locking) to share state safely and prevent concurrent conflicts.

## Challenges

- I ran `terraform plan` from the root repository folder instead of the Terraform directory and got "No configuration files", which reminded me  
  to check my working directory (`cd infra/`) before running CLI commands.
- The AMI replacement problem: Because the AMI data source resolves to the latest Ubuntu image, a future `terraform apply` would see a newer AMI
  ID and force-replace (destroy and recreate) the live VM. Even though `terraform plan` showed no changes at the time, AI spotted this hidden risk while explaining the plan output and added `lifecycle { ignore_changes = [ami] }` (commit 6112857), after which I re-ran `terraform plan` to confirm there were no changes.

## AI use

- AI wrote all the `.tf` configuration files.
- AI left Terraform plan files out of `.gitignore` (caught by AI and fixed before committing) and initially omitted `ignore_changes = [ami]` on 
  the EC2 instance (caught by AI after the VM was already live, then fixed and verified with `terraform plan`).
