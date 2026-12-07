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

variable "github_repo" {
  description = "GitHub repository (owner/name) allowed to deploy through OIDC"
  type        = string
  default     = "wachira7/devopsil-takehome"
}

variable "db_password_parameter" {
  description = "Name of the SSM SecureString parameter holding the database password (created by hand, never in Terraform state)"
  type        = string
  default     = "/devopsil/db_password"
}
