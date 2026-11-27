variable "name" {
  description = "Nome da tabela DynamoDB."
  type        = string
}

variable "partition_key" {
  description = "Nome da chave de partição."
  type        = string
}

variable "partition_key_type" {
  description = "Tipo escalar da chave de partição."
  type        = string
  default     = "S"

  validation {
    condition     = contains(["S", "N", "B"], var.partition_key_type)
    error_message = "Use S, N ou B para o tipo da chave de partição."
  }
}

variable "tags" {
  description = "Tags associadas ao recurso."
  type        = map(string)
  default     = {}
}
