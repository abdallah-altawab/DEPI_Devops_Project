output "api_url" {
  value = "http://localhost:${var.api_port}"
}

output "network_name" {
  value = docker_network.app.name
}

output "db_volume" {
  value = docker_volume.db_data.name
}
