output "state_bucket" {
  description = "Put this in projects/<project>/<env>.tfbackend as bucket."
  value       = aws_s3_bucket.state.bucket
}

output "plan_role_arns" {
  description = "Set each as the AWS_PLAN_ROLE_ARN variable on the matching GitHub Environment."
  value       = { for env, role in aws_iam_role.plan : env => role.arn }
}

output "claude_review_role_arn" {
  description = "Set as the AWS_CLAUDE_REVIEW_ROLE_ARN Actions variable in each repo in claude_review_repositories."
  value       = one(aws_iam_role.claude_review[*].arn)
}

output "claude_review_secret_name" {
  description = "Put the Anthropic API key into this secret after apply."
  value       = one(aws_secretsmanager_secret.anthropic_api_key[*].name)
}
