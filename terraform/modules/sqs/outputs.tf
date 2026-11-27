output "url" {
  description = "URL da fila retornada pelo provider."
  value       = aws_sqs_queue.this.url
}

output "arn" {
  description = "ARN da fila."
  value       = aws_sqs_queue.this.arn
}
