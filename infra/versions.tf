terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # any 6.x release; .terraform.lock.hcl pins the exact one
    }
  }

  # State is kept locally (terraform.tfstate, gitignored). Single operator,
  # short-lived environment: everything is removed with `terraform destroy`.
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  # Every resource gets these tags, so it is easy to see (and bill) what belongs to this project.
  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}
