output "name" {
  description = "Nome da role."
  value       = aws_iam_role.this.name
}

output "arn" {
  description = "ARN da role."
  value       = aws_iam_role.this.arn
}
