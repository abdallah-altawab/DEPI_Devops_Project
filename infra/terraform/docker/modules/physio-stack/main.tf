terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }
}

locals {
  database_url = "postgresql+psycopg://${var.postgres_user}:${var.postgres_password}@physio-db:5432/${var.postgres_db}"
  api_image    = "physio-api:tf"

  app_files = setunion(
    fileset(var.repo_root, "Dockerfile"),
    fileset(var.repo_root, "requirements.txt"),
    fileset(var.repo_root, "app/**"),
    fileset(var.repo_root, "alembic/**"),
    fileset(var.repo_root, "alembic.ini"),
  )
}

resource "docker_network" "app" {
  name = "physio-net"
}

resource "docker_volume" "db_data" {
  name = "physio-db-data"
}

resource "docker_image" "postgres" {
  name = var.postgres_image
}

resource "null_resource" "api_image_build" {
  triggers = {
    files_hash = sha256(join(",", [for f in local.app_files : filesha256("${var.repo_root}/${f}")]))
    image_name = local.api_image
  }

  provisioner "local-exec" {
    command = "docker build -t ${local.api_image} --target runtime ${var.repo_root}"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "docker rmi ${self.triggers.image_name} || true"
  }
}

resource "docker_container" "db" {
  name  = "physio-db"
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
    test     = ["CMD-SHELL", "pg_isready -U ${var.postgres_user} -d ${var.postgres_db}"]
    interval = "10s"
    timeout  = "5s"
    retries  = 5
  }

  restart = "unless-stopped"
}

resource "docker_container" "migrate" {
  name  = "physio-migrate"
  image = local.api_image

  command = ["alembic", "upgrade", "head"]
  env     = ["DATABASE_URL=${local.database_url}"]

  networks_advanced {
    name = docker_network.app.name
  }

  depends_on = [docker_container.db, null_resource.api_image_build]
  must_run   = false
  restart    = "no"
}

resource "docker_container" "api" {
  name  = "physio-api"
  image = local.api_image

  env = ["DATABASE_URL=${local.database_url}"]

  networks_advanced {
    name = docker_network.app.name
  }

  ports {
    internal = 8000
    external = var.api_port
  }

  healthcheck {
    test         = ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/ready', timeout=3)"]
    interval     = "15s"
    timeout      = "5s"
    retries      = 3
    start_period = "20s"
  }

  restart    = "unless-stopped"
  depends_on = [docker_container.migrate]
}