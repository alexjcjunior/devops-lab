output "name" {
  description = "Nome da tabela."
  value       = aws_dynamodb_table.this.name
}

output "arn" {
  description = "ARN da tabela."
  value       = aws_dynamodb_table.this.arn
}
