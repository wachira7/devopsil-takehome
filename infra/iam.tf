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

# An instance profile is the container EC2 uses to hand a role to an instance.
resource "aws_iam_instance_profile" "web" {
  name = "${var.project}-web-profile"
  role = aws_iam_role.web.name
}
