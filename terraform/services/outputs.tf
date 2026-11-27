output "reports_role_arn" {
  description = "ARN da role de relatórios."
  value       = module.reports_role.arn
}

output "reports_queue_url" {
  description = "URL da fila de relatórios."
  value       = module.reports_queue.url
}

output "reports_table_name" {
  description = "Nome da tabela de relatórios."
  value       = module.reports_table.name
}
