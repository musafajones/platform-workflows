variable "project" {
  description = "Project whose state bucket and plan roles to create."
  type        = string
  default     = "cloud-phone"
}

variable "region" {
  description = "AWS region for the state bucket."
  type        = string
  default     = "us-east-1"
}

variable "github_repository" {
  description = "owner/repo that runs the workflows (the only repo the roles trust)."
  type        = string
  default     = "musafajones/platform-workflows"
}

variable "environments" {
  description = "Environments that get their own plan role and state key."
  type        = set(string)
  default     = ["workloads-dev", "workloads-stage", "workloads-prod", "security"]
}

variable "create_oidc_provider" {
  description = "Set false if this AWS account already has the GitHub OIDC provider."
  type        = bool
  default     = true
}

variable "claude_review_repositories" {
  description = "owner/repo list whose pull_request runs may read the Anthropic API key. Empty = don't create the Claude review secret and role."
  type        = list(string)
  default = [
    "musafajones/platform-workflows",
    "musafajones/Cloud-Phone",
  ]

  validation {
    condition     = alltrue([for r in var.claude_review_repositories : can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", r))])
    error_message = "Each entry must be owner/repo, with no wildcards."
  }
}

variable "claude_review_secret_name" {
  description = "Secrets Manager name for the Anthropic API key."
  type        = string
  default     = "ci/anthropic-api-key"
}
