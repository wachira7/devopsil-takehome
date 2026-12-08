# IAM role for the EC2 instance. Software on the VM gets short-lived,
# automatically rotated credentials from the instance metadata service
# (IMDSv2 only, see compute.tf), so no access keys are ever stored on disk.

# Trust policy: only the EC2 service may assume this role.
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "web" {
  name               = "${var.project}-web-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

# Task 4: the VM may list the files bucket and download from it, nothing else.
# No PutObject or DeleteObject, so a compromised VM cannot change or wipe files.
data "aws_iam_policy_document" "files_read" {
  statement {
    sid       = "ListFilesBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.files.arn] # ListBucket applies to the bucket itself
  }

  statement {
    sid       = "ReadFiles"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.files.arn}/*"] # GetObject applies to the objects
  }
}

resource "aws_iam_role_policy" "files_read" {
  name   = "files-read-only"
  role   = aws_iam_role.web.id
  policy = data.aws_iam_policy_document.files_read.json
}

# Task 6: what the VM needs to be deployed to.
#   - Talk to Systems Manager, so the pipeline can run commands on it (Run
#     Command) and so the operator can open a shell without SSH (Session
#     Manager). These are the minimum actions the SSM agent needs; the AWS
#     managed policy AmazonSSMManagedInstanceCore was not used because it also
#     grants ssm:GetParameter on every parameter in the account.
#   - Download release files from the artifacts bucket.
#   - Read the one database password parameter (a SecureString encrypted with
#     the AWS-managed aws/ssm key, whose key policy already allows decryption
#     through SSM for principals in this account).
#   - Task 7: read the two alerting parameters (SMTP password, alert address).
data "aws_iam_policy_document" "deploy_target" {
  statement {
    sid = "SsmAgent"
    actions = [
      "ssm:UpdateInstanceInformation",
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
      "ec2messages:AcknowledgeMessage",
      "ec2messages:DeleteMessage",
      "ec2messages:FailMessage",
      "ec2messages:GetEndpoint",
      "ec2messages:GetMessages",
      "ec2messages:SendReply",
    ]
    resources = ["*"] # the ssmmessages/ec2messages actions do not support resource-level permissions
  }

  statement {
    sid       = "ReadReleases"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.artifacts.arn}/releases/*"]
  }

  statement {
    sid       = "ReadDbPassword"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${var.db_password_parameter}"]
  }

  # Task 7: what Alertmanager needs to send email. Named one by one, not
  # /devopsil/*, so the VM cannot read any other parameter.
  statement {
    sid     = "ReadAlertingParameters"
    actions = ["ssm:GetParameter"]
    resources = [
      "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${var.smtp_password_parameter}",
      aws_ssm_parameter.alert_email.arn,
    ]
  }
}

resource "aws_iam_role_policy" "deploy_target" {
  name   = "deploy-target"
  role   = aws_iam_role.web.id
  policy = data.aws_iam_policy_document.deploy_target.json
}

# An instance profile is the container EC2 uses to hand a role to an instance.
resource "aws_iam_instance_profile" "web" {
  name = "${var.project}-web-profile"
  role = aws_iam_role.web.name
}
