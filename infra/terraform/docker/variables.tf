variable "postgres_password" {
  description = "Password for the physio Postgres user"
  type        = string
  sensitive   = true
  validation {
    condition     = length(var.postgres_password) >= 16
    error_message = "Supply a password of at least 16 characters."
  }
}

variable "api_port" {
  description = "Host port that exposes the Physio API"
  type        = number
  default     = 8001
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
variable "build_context" {
  description = "Optional clean Linux build context"
  type        = string
  default     = null

  validation {
    condition = var.build_context == null ? true : (
      fileexists("${var.build_context}/Dockerfile") &&
      fileexists("${var.build_context}/requirements.txt") &&
      fileexists("${var.build_context}/alembic.ini")
    )
    error_message = "Build context must contain the required application build files."
  }
}
