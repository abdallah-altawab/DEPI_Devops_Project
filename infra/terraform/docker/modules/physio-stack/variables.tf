variable "repo_root" {
  description = "Absolute path to the repository root"
  type        = string
}

variable "postgres_db" {
  type    = string
  default = "physio_db"

  validation {
    condition     = can(regex("^[a-zA-Z_][a-zA-Z0-9_]{0,62}$", var.postgres_db))
    error_message = "Use a valid database identifier, up to 63 characters."
  }
}

variable "postgres_user" {
  type    = string
  default = "physio_user"

  validation {
    condition     = can(regex("^[a-zA-Z_][a-zA-Z0-9_]{0,62}$", var.postgres_user))
    error_message = "Use a valid database user identifier, up to 63 characters."
  }
}

variable "postgres_password" {
  type      = string
  sensitive = true

  validation {
    condition     = length(var.postgres_password) >= 16
    error_message = "Supply a password of at least 16 characters."
  }
}

variable "postgres_image" {
  type    = string
  default = "postgres:16"
}

variable "api_port" {
  type    = number
  default = 8001

  validation {
    condition     = var.api_port >= 1024 && var.api_port <= 65535 && floor(var.api_port) == var.api_port
    error_message = "API port must be an integer between 1024 and 65535."
  }
}

variable "resource_prefix" {
  description = "Unique prefix for this Docker stack"
  type        = string
  default     = "physio"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,29}$", var.resource_prefix))
    error_message = "Use 3–30 lowercase letters, digits or hyphens, starting with a letter."
  }
}
