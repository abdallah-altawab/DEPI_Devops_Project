variable "repo_root" {
  description = "Absolute path to the repository root (where the Dockerfile lives)"
  type        = string
}

variable "postgres_db" {
  type    = string
  default = "physio_db"
}

variable "postgres_user" {
  type    = string
  default = "physio_user"
}

variable "postgres_password" {
  type      = string
  sensitive = true
}

variable "postgres_image" {
  type    = string
  default = "postgres:16"
}

variable "api_port" {
  type    = number
  default = 8001
}