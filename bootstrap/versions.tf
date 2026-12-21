terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }

  # Bootstrap keeps LOCAL state on purpose: it creates the bucket that every
  # other stack uses for remote state, so it can't store its own state there.
  # Apply it once from a laptop with admin credentials and keep the state file safe.
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Stack     = "platform-workflows-bootstrap"
    }
  }
}
