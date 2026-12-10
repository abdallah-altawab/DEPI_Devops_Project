mock_provider "docker" {}

variables {
  postgres_password = "test-only-not-a-real-secret"
}

run "startup_gates" {
  command = plan
  module {
    source = "./modules/physio-stack"
  }
  variables {
    repo_root = "../../.."
  }
  assert {
    condition     = docker_container.db.wait && docker_container.db.wait_timeout == 120
    error_message = "Postgres must be healthy before migration starts."
  }
  assert {
    condition     = docker_container.migrate.attach && !docker_container.migrate.must_run
    error_message = "Migration must finish before returning to Terraform."
  }
  assert {
    condition     = docker_container.api.wait
    error_message = "Terraform must wait for API readiness."
  }
}

run "migration_failure_blocks_dependents" {
  command = apply
  module {
    source = "./modules/physio-stack"
  }
  variables {
    repo_root = "../../.."
  }
  override_resource {
    target = docker_container.migrate
    values = { exit_code = 1 }
  }
  expect_failures = [docker_container.migrate]
}

run "reject_privileged_port" {
  command = plan
  variables {
    api_port = 80
  }
  expect_failures = [var.api_port]
}
