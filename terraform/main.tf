module "relatorios" {
  source = "./modules/s3"

  bucket_name       = "devops-lab-relatorios"
  versioning_status = "Enabled"
  tags = {
    Name        = "devops-lab-relatorios"
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}
