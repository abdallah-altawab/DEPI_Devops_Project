module "physio_stack" {
  source = "./modules/physio-stack"

  repo_root         = "${path.module}/../../.."
  postgres_password = var.postgres_password
  api_port          = var.api_port
}