output "public_ip" {
  description = "Elastic IP of the web server"
  value       = aws_eip.web.public_ip
}

output "website_url" {
  value = "http://${aws_eip.web.public_ip}"
}

output "ssh_command" {
  value = "ssh ubuntu@${aws_eip.web.public_ip}"
}

output "instance_id" {
  value = aws_instance.web.id
}

output "files_bucket" {
  description = "Private S3 bucket for Task 4"
  value       = aws_s3_bucket.files.bucket
}

output "artifacts_bucket" {
  description = "Private S3 bucket for CI build artifacts (Task 6)"
  value       = aws_s3_bucket.artifacts.bucket
}

output "github_deploy_role_arn" {
  description = "Role GitHub Actions assumes through OIDC (set as repo variable AWS_DEPLOY_ROLE_ARN)"
  value       = aws_iam_role.github_deploy.arn
}
