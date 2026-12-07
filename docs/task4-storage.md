# Task 4 — Cloud storage (AWS S3)

## What was built

A private S3 bucket defined in Terraform ([infra/storage.tf](../infra/storage.tf)), plus an
IAM role that lets the EC2 instance read from it ([infra/iam.tf](../infra/iam.tf)).
Bucket: `devopsil-files-<account-id>` (the account ID makes the global name unique).

| Requirement | How it is met |
|---|---|
| Create storage | S3 bucket in Terraform, `us-east-1` |
| Upload a file | `aws s3 cp` from the laptop (operator's IAM user) |
| Access permissions | Block Public Access (all 4 settings), ACLs disabled (`BucketOwnerEnforced`), bucket policy denies non-HTTPS requests, EC2 role limited to `s3:ListBucket` + `s3:GetObject` |
| Retrieve with CLI tools | `aws s3 cp` on the laptop and on the VM (VM uses its role, no keys), `curl` with a presigned URL |
| Storage features | SSE-S3 encryption at rest, versioning, lifecycle rule (old versions deleted after 30 days, incomplete uploads after 7), presigned URLs |

### Who can do what

| Who | Access | Why |
|---|---|---|
| Anonymous (internet) | Nothing (403) | Block Public Access + no public policy |
| Anyone over plain HTTP | Nothing, not even admins | Explicit `Deny` when `aws:SecureTransport` is false; an explicit Deny overrides any Allow |
| EC2 instance role | List the bucket, download objects | Read-only: a compromised VM cannot change or delete files |
| Holder of a presigned URL | Download one object until the URL expires | Temporary sharing without making anything public |
| Operator (`devopsil-admin`) | Full access over HTTPS | IAM user policy |

## How to run / verify

```bash
cd infra
terraform apply                                     # creates the bucket and the instance role
export AWS_PROFILE=devopsil
B=$(terraform output -raw files_bucket)

# Upload
echo "Hello from Task 4 - $(date -u)" > ~/task4-sample.txt
aws s3 cp ~/task4-sample.txt s3://$B/task4/sample.txt
aws s3api head-object --bucket $B --key task4/sample.txt          # ServerSideEncryption AES256, VersionId

# Access control
curl -s -o /dev/null -w "%{http_code}\n" https://$B.s3.amazonaws.com/task4/sample.txt   # 403
aws s3api get-public-access-block --bucket $B                                         # all true
aws s3 ls s3://$B/task4/ --endpoint-url http://s3.us-east-1.amazonaws.com              # AccessDenied (explicit deny)

# Presigned URL: works, then expires
URL=$(aws s3 presign s3://$B/task4/sample.txt --expires-in 60)
curl -s "$URL"                                      # file contents
sleep 65; curl -s -o /dev/null -w "%{http_code}\n" "$URL"                             # 403
```

On the VM (`ssh ubuntu@<ip>`):

```bash
sudo snap install aws-cli --classic
export AWS_DEFAULT_REGION=us-east-1
ls ~/.aws                                           # no such directory: no keys on the VM
aws sts get-caller-identity                         # assumed-role/devopsil-web-role/<instance-id>
aws s3 cp s3://<bucket>/task4/sample.txt -          # download works
aws s3 cp /etc/hostname s3://<bucket>/task4/x.txt   # AccessDenied: role is read-only
```

## Verified (2026-12-07)

Upload OK, object encrypted (AES256) with a version ID · anonymous request 403 · Block
Public Access all true · plain HTTP refused for the admin user with "explicit deny in a
resource-based policy" · presigned URL returned the file, then 403 after expiry · on the VM:
no credentials file, identity is the instance role, download OK, upload AccessDenied.

## Screenshots

From the laptop: upload, encryption + version, anonymous 403, Block Public Access, HTTP
denied, presigned URL before and after expiry:

![Laptop access checks](screenshots/task4-laptop-access-checks.png)

On the VM: no keys on disk, identity is the instance role, download works, upload is denied
(the first two attempts show a placeholder `<bucket>` typed literally):

![VM role checks](screenshots/task4-vm-role-checks.png)

## Approach
- Instead of creating the bucket by hand in the console, I defined the S3 bucket (`infra/storage.tf`) and the EC2 instance profile (`infra/iam.tf`) in Terraform. Because editing `cloud-init.yaml` would have destroyed and recreated the running VM due to `user_data_replace_on_change`, we left cloud-init untouched and attached the instance profile in place.
- To keep the bucket private by default, I turned on all four Block Public Access settings, disabled ACLs with `BucketOwnerEnforced`, and added a bucket policy that blocks plain HTTP requests even for admin users. I also enabled SSE-S3 encryption, versioning, and a 30-day lifecycle rule to clean up old versions.
- Rather than putting static AWS access keys on the VM, I gave the instance an IAM role (`devopsil-web-role`) with read-only permissions (`s3:ListBucket` and `s3:GetObject`), and used presigned URLs when I needed temporary access without opening the bucket.

## Challenges
- Around 21:30 on 2026-12-07, my SSH connection timed out while the HTTP page still loaded normally. My ISP had changed my public IP address, so the `/32` SSH rule blocked me. I updated `tfvars`, ran a normal terraform plan and apply to update the security group rule in place, and added `infra/update-ssh-ip.sh` afterwards so future IP updates can prompt before running a targeted apply.
- When I ran the verification commands on the VM from AI's instructions, I pasted `<bucket>` literally at first, which made bash treat `<` and `>` as file redirections until I replaced it with my real bucket name.

## AI use
- AI (Claude Code) drafted `infra/storage.tf` and `infra/iam.tf`, and flagged beforehand that changing `cloud-init.yaml` would force the VM to rebuild because of `user_data_replace_on_change`.
- AI also provided the AWS CLI and curl verification commands I used to test uploads, encryption, public access blocks, plain HTTP denials, presigned URLs, and the VM instance role.
- I decided on the Terraform and keyless instance role setup, ran `terraform apply tfplan` myself, and executed all the laptop and VM verification checks.
