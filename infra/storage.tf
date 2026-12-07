# Task 4: a private S3 bucket for files. Nothing in it is public; access is
# through IAM (the operator's user, the EC2 instance role) or a presigned URL.

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "files" {
  # Bucket names are global across all AWS accounts, so the account ID is
  # appended to make the name unique without random suffixes.
  bucket = "${var.project}-files-${data.aws_caller_identity.current.account_id}"

  # Lets `terraform destroy` remove the bucket even if objects are still in it.
  # Fine for a short-lived assessment; in production this would be false.
  force_destroy = true

  tags = { Name = "${var.project}-files" }
}

# Blocks every way of making the bucket or its objects public (public ACLs,
# public bucket policies), even if someone tries to add one later.
resource "aws_s3_bucket_public_access_block" "files" {
  bucket = aws_s3_bucket.files.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

# Turns ACLs off completely: the bucket owner owns every object, and access
# is decided only by IAM and the bucket policy (one place to look).
resource "aws_s3_bucket_ownership_controls" "files" {
  bucket = aws_s3_bucket.files.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Encrypt objects at rest with S3-managed keys (SSE-S3). S3 does this by
# default since 2023; declaring it makes the intent explicit and reviewable.
resource "aws_s3_bucket_server_side_encryption_configuration" "files" {
  bucket = aws_s3_bucket.files.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Keep old versions of overwritten or deleted objects, so a mistake can be undone.
resource "aws_s3_bucket_versioning" "files" {
  bucket = aws_s3_bucket.files.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Versioning keeps every old copy forever unless told otherwise. Delete old
# versions after 30 days to keep storage (and cost) bounded.
resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = aws_s3_bucket.files.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {} # applies to every object in the bucket

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # Lifecycle rules on noncurrent versions need versioning switched on first.
  depends_on = [aws_s3_bucket_versioning.files]
}

# Refuse any request that does not use HTTPS, so file contents and
# credentials are never sent over plain HTTP.
resource "aws_s3_bucket_policy" "files" {
  bucket = aws_s3_bucket.files.id
  policy = data.aws_iam_policy_document.files_tls_only.json

  # Apply after the public access block, so there is never a moment where a
  # policy exists on a bucket that is not yet locked down.
  depends_on = [aws_s3_bucket_public_access_block.files]
}

data "aws_iam_policy_document" "files_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.files.arn,
      "${aws_s3_bucket.files.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}
