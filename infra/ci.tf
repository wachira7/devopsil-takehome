# Task 6: let GitHub Actions deploy without storing any AWS keys in GitHub.
#
# How it works: each workflow run gets a short-lived OIDC token from GitHub,
# signed by GitHub and naming the repo and branch it runs for. AWS checks the
# token against this provider and, if the trust policy below matches, hands
# back temporary credentials for the deploy role (valid ~1 hour).

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"] # the "audience" the token must be issued for
}

# Trust policy: only workflow runs on the main branch of this one repository
# may assume the role. Pull requests, other branches and forks get a
# different "sub" claim and are refused. The claim looks like
#   repo:wachira7@114536110/devopsil-takehome@1482609430:ref:refs/heads/main
# (see the variable's description for why it contains numeric IDs).
data "aws_iam_policy_document" "github_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_oidc_subject_prefix}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name                 = "${var.project}-github-deploy"
  assume_role_policy   = data.aws_iam_policy_document.github_assume.json
  max_session_duration = 3600
}

# What the pipeline may do, and nothing more:
#   1. upload release files to the artifacts bucket (no read, no delete);
#   2. run the AWS-RunShellScript document on this one instance;
#   3. read back the result of the commands it sent.
data "aws_iam_policy_document" "github_deploy" {
  statement {
    sid       = "UploadReleases"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.artifacts.arn}/releases/*"]
  }

  statement {
    sid     = "RunDeployOnWebServer"
    actions = ["ssm:SendCommand"]
    # SendCommand is checked against both the target instance and the document.
    resources = [
      aws_instance.web.arn,
      "arn:aws:ssm:${var.region}::document/AWS-RunShellScript",
    ]
  }

  statement {
    sid     = "ReadCommandResult"
    actions = ["ssm:GetCommandInvocation"]
    # GetCommandInvocation does not support resource-level permissions, so it
    # has to be "*". It only reads command output, it cannot change anything.
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "deploy"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}
