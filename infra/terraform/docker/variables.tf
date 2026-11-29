variable "postgres_password" {
  description = "Password for the physio Postgres user"
  type        = string
  sensitive   = true
}

variable "api_port" {
  description = "Host port that exposes the Physio API"
  type        = number
  default     = 8001
}