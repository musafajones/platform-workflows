# ------------------------------------------------ Claude PR review: API key
#
# One Anthropic API key, kept in Secrets Manager, read at run time by the
# Claude review workflows in the repos listed in var.claude_review_repositories.
# No repo stores the key as a GitHub secret. Rotating it is one put-secret-value.
#
# Terraform creates the secret but never its value: a value set here would sit
# in plain text in the state file. Put it in yourself after apply (see README).
#
# This is account-wide, not per project. If you apply bootstrap for another
# project in the same account, set claude_review_repositories = [] there.

locals {
  claude_review_enabled = length(var.claude_review_repositories) > 0
}

resource "aws_secretsmanager_secret" "anthropic_api_key" {
  count = local.claude_review_enabled ? 1 : 0

  name                    = var.claude_review_secret_name
  description             = "Anthropic API key for the Claude PR review workflows (value set by hand, not by Terraform)."
  recovery_window_in_days = 7
  # Encrypted with the AWS-managed aws/secretsmanager key. A customer-managed
  # key would add a key policy to maintain and $1/month, for no gain here.
}

data "aws_iam_policy_document" "claude_review_trust" {
  count = local.claude_review_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    # Only pull_request runs in the listed repos. Runs for PRs from forks get no
    # OIDC token (id-token can't be granted to them), and the workflows also
    # refuse fork PRs before this step.
    condition {
      test     = "StringEquals"
      variable = "${local.github_host}:sub"
      values   = [for repo in var.claude_review_repositories : "repo:${repo}:pull_request"]
    }
  }
}

resource "aws_iam_role" "claude_review" {
  count = local.claude_review_enabled ? 1 : 0

  name                 = "gha-claude-review"
  description          = "GitHub Actions: read the Anthropic API key for Claude PR reviews"
  assume_role_policy   = data.aws_iam_policy_document.claude_review_trust[0].json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "claude_review_read" {
  count = local.claude_review_enabled ? 1 : 0

  statement {
    sid       = "ReadAnthropicApiKey"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.anthropic_api_key[0].arn]
  }
}

resource "aws_iam_role_policy" "claude_review_read" {
  count = local.claude_review_enabled ? 1 : 0

  name   = "read-anthropic-api-key"
  role   = aws_iam_role.claude_review[0].id
  policy = data.aws_iam_policy_document.claude_review_read[0].json
}
