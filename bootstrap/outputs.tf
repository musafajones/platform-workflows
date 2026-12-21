output "state_bucket" {
  description = "Put this in projects/<project>/<env>.tfbackend as bucket."
  value       = aws_s3_bucket.state.bucket
}

output "plan_role_arns" {
  description = "Set each as the AWS_PLAN_ROLE_ARN variable on the matching GitHub Environment."
  value       = { for env, role in aws_iam_role.plan : env => role.arn }
}
