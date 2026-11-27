locals {
  prefix = "devops-lab"
  tags = {
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}

module "reports_role" {
  source = "../modules/iam"
  name   = "${local.prefix}-relatorios-role"
  tags   = merge(local.tags, { Name = "${local.prefix}-relatorios-role" })

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

module "reports_queue" {
  source = "../modules/sqs"
  name   = "${local.prefix}-relatorios-fila"
  tags   = merge(local.tags, { Name = "${local.prefix}-relatorios-fila" })
}

module "reports_table" {
  source        = "../modules/dynamodb"
  name          = "${local.prefix}-relatorios-indice"
  partition_key = "report_id"
  tags          = merge(local.tags, { Name = "${local.prefix}-relatorios-indice" })
}
