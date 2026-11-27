variable "bucket_name" {
  description = "Nome do bucket S3."
  type        = string
}

variable "versioning_status" {
  description = "Estado do versionamento do bucket."
  type        = string
  default     = "Enabled"

  validation {
    condition     = contains(["Enabled", "Suspended"], var.versioning_status)
    error_message = "Use Enabled ou Suspended para o versionamento S3."
  }
}

variable "tags" {
  description = "Tags associadas ao recurso."
  type        = map(string)
  default     = {}
}
