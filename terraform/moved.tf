moved {
  from = aws_s3_bucket.relatorios
  to   = module.relatorios.aws_s3_bucket.this
}

moved {
  from = aws_s3_bucket_versioning.relatorios
  to   = module.relatorios.aws_s3_bucket_versioning.this
}
