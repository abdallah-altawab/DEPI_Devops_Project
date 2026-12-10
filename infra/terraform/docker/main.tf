module "physio_stack" {
  source = "./modules/physio-stack"

  repo_root = var.build_context == null ? abspath(
    "${path.module}/../../.."
  ) : abspath(var.build_context)

  postgres_password = var.postgres_password
  api_port          = var.api_port
  resource_prefix   = var.resource_prefix
}
