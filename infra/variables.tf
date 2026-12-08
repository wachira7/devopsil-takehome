variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "Named AWS CLI profile with credentials (from `aws configure --profile`)"
  type        = string
  default     = "devopsil"
}

variable "project" {
  description = "Name prefix and tag for all resources"
  type        = string
  default     = "devopsil"
}

variable "vpc_cidr" {
  description = "Address range for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Address range for the public subnet (must sit inside vpc_cidr)"
  type        = string
  default     = "10.0.1.0/24"
}

variable "ssh_allowed_cidr" {
  description = "The only address range allowed to SSH in, e.g. \"203.0.113.10/32\" (your public IP)"
  type        = string

  validation {
    condition     = can(cidrhost(var.ssh_allowed_cidr, 0)) && var.ssh_allowed_cidr != "0.0.0.0/0"
    error_message = "ssh_allowed_cidr must be a valid CIDR and must not be 0.0.0.0/0 (SSH open to the world)."
  }
}

variable "public_key_path" {
  description = "Path to the SSH public key installed on the instance"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "instance_type" {
  description = "EC2 instance size (t3.micro is free-tier eligible)"
  type        = string
  default     = "t3.micro"
}

variable "github_oidc_subject_prefix" {
  description = <<-EOT
    Start of the OIDC "sub" claim GitHub issues for this repository. GitHub uses
    immutable subjects here: owner and repo names plus their numeric IDs, so a
    deleted and re-created repo with the same name does not match. Read it with:
      gh api repos/OWNER/REPO/actions/oidc/customization/sub --jq .sub_claim_prefix
  EOT
  type        = string
  default     = "repo:wachira7@114536110/devopsil-takehome@1482609430"
}

variable "db_password_parameter" {
  description = "Name of the SSM SecureString parameter holding the database password (created by hand, never in Terraform state)"
  type        = string
  default     = "/devopsil/db_password"
}

variable "alert_email" {
  description = "Address that receives alert emails from CloudWatch (SNS) and Alertmanager. Also the Gmail account Alertmanager sends from."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

variable "alert_email_parameter" {
  description = "Name of the SSM String parameter holding the alert address (created by Terraform from alert_email)"
  type        = string
  default     = "/devopsil/alertmanager/email"
}

variable "smtp_password_parameter" {
  description = "Name of the SSM SecureString parameter holding the Gmail app password for Alertmanager (created by hand, never in Terraform state)"
  type        = string
  default     = "/devopsil/alertmanager/smtp_password"
}
