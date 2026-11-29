output "api_url" {
  description = "URL of the Physio API"
  value       = module.physio_stack.api_url
}

output "network_name" {
  description = "Docker network created for the stack"
  value       = module.physio_stack.network_name
}

output "db_volume" {
  description = "Persistent volume holding Postgres data"
  value       = module.physio_stack.db_volume
}