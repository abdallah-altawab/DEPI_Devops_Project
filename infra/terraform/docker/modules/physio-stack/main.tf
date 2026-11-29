terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}

locals {
  # Same DATABASE_URL as docker-compose; host is the db container name
  database_url = "postgresql+psycopg://${var.postgres_user}:${var.postgres_password}@physio-db:5432/${var.postgres_db}"
}

# Network and storage

resource "docker_network" "app" {
  name = "physio-net"
}

resource "docker_volume" "db_data" {
  name = "physio-db-data"
}

# Images

resource "docker_image" "postgres" {
  name = var.postgres_image
}

resource "docker_image" "api" {
  name = "physio-api:tf"

  build {
    context    = var.repo_root
    dockerfile = "Dockerfile"
    target     = "runtime"
  }
}

# Database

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

# Migrations: runs once, then exits

resource "docker_container" "migrate" {
  name  = "physio-migrate"
  image = docker_image.api.image_id

  command = ["alembic", "upgrade", "head"]
  env     = ["DATABASE_URL=${local.database_url}"]

  networks_advanced {
    name = docker_network.app.name
  }

  depends_on = [docker_container.db]
  must_run   = false
  restart    = "no"
}

# API

resource "docker_container" "api" {
  name  = "physio-api"
  image = docker_image.api.image_id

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