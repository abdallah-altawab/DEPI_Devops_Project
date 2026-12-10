terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "= 3.9.0"
    }
  }
}

locals {
  database_env = [
    "POSTGRES_DB=${var.postgres_db}",
    "POSTGRES_USER=${var.postgres_user}",
    "POSTGRES_PASSWORD=${var.postgres_password}",
    "POSTGRES_HOST=${var.resource_prefix}-db",
    "POSTGRES_PORT=5432",
  ]

  app_files = [for f in setunion(
    fileset(var.repo_root, "Dockerfile"),
    fileset(var.repo_root, ".dockerignore"),
    fileset(var.repo_root, "requirements.txt"),
    fileset(var.repo_root, "app/**"),
    fileset(var.repo_root, "alembic/**"),
    fileset(var.repo_root, "alembic.ini"),
  ) : f if !strcontains(f, "__pycache__") && !endswith(f, ".pyc")]
}

resource "docker_network" "app" {
  name = "${var.resource_prefix}-net"
}

resource "docker_volume" "db_data" {
  name = "${var.resource_prefix}-db-data"
}

resource "docker_image" "postgres" {
  name = var.postgres_image
}

resource "docker_image" "api" {
  name         = "${var.resource_prefix}-api:tf"
  keep_locally = true

  build {
    context = abspath(var.repo_root)
    target  = "runtime"
  }

  triggers = {
    source_hash = sha256(join(",", [
      for f in sort(local.app_files) :
      "${f}:${filesha256("${var.repo_root}/${f}")}"
    ]))
  }
}

resource "docker_container" "db" {
  name  = "${var.resource_prefix}-db"
  image = docker_image.postgres.image_id

  env = [
    "POSTGRES_DB=${var.postgres_db}",
    "POSTGRES_USER=${var.postgres_user}",
    "POSTGRES_PASSWORD=${var.postgres_password}",
  ]

  networks_advanced {
    name = docker_network.app.name
  }

  mounts {
    target = "/var/lib/postgresql/data"
    source = docker_volume.db_data.name
    type   = "volume"
  }

  healthcheck {
    test = [
      "CMD-SHELL",
      "pg_isready -U ${var.postgres_user} -d ${var.postgres_db}",
    ]
    interval = "10s"
    timeout  = "5s"
    retries  = 5
  }

  restart      = "unless-stopped"
  wait         = true
  wait_timeout = 120
}

resource "docker_container" "migrate" {
  name  = "${var.resource_prefix}-migrate"
  image = docker_image.api.image_id

  # Wait for migration completion, with a bounded execution time.
  command = [
    "python",
    "-c",
    "import subprocess,sys; sys.exit(subprocess.run(['alembic','upgrade','head'], timeout=300).returncode)",
  ]

  env = local.database_env

  networks_advanced {
    name = docker_network.app.name
  }

  depends_on = [docker_container.db]
  attach     = true
  must_run   = false
  restart    = "no"

  lifecycle {
    replace_triggered_by = [docker_container.db]

    postcondition {
      condition     = self.exit_code == 0
      error_message = "Migration failed. API creation is blocked; inspect ${var.resource_prefix}-migrate logs."
    }
  }
}

resource "docker_container" "api" {
  name  = "${var.resource_prefix}-api"
  image = docker_image.api.image_id

  env = local.database_env

  networks_advanced {
    name = docker_network.app.name
  }

  ports {
    internal = 8000
    external = var.api_port
    ip       = "127.0.0.1"
  }

  healthcheck {
    test = [
      "CMD",
      "python",
      "-c",
      "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/ready', timeout=3)",
    ]
    interval     = "15s"
    timeout      = "5s"
    retries      = 3
    start_period = "20s"
  }

  restart      = "unless-stopped"
  wait         = true
  wait_timeout = 120
  depends_on   = [docker_container.migrate]

  lifecycle {
    replace_triggered_by = [docker_container.migrate]
  }
}
