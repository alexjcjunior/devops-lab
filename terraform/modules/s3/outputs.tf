output "bucket_name" {
  description = "Nome do bucket."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN do bucket."
  value       = aws_s3_bucket.this.arn
}

output "versioning_status" {
  description = "Status do versionamento."
  value       = aws_s3_bucket_versioning.this.versioning_configuration[0].status
}
