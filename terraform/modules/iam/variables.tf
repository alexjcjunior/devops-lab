variable "name" {
  description = "Nome da role IAM."
  type        = string
}

variable "assume_role_policy" {
  description = "Documento JSON da política de confiança da role."
  type        = string

  validation {
    condition     = can(jsondecode(var.assume_role_policy).Statement)
    error_message = "Forneça uma política JSON com Statement."
  }
}

variable "tags" {
  description = "Tags associadas ao recurso."
  type        = map(string)
  default     = {}
}
