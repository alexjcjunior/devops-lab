variable "name" {
  description = "Nome da fila SQS Standard."
  type        = string
}

variable "visibility_timeout_seconds" {
  description = "Tempo durante o qual a mensagem fica invisível após leitura."
  type        = number
  default     = 30
}

variable "message_retention_seconds" {
  description = "Tempo de retenção das mensagens."
  type        = number
  default     = 345600
}

variable "tags" {
  description = "Tags associadas ao recurso."
  type        = map(string)
  default     = {}
}
