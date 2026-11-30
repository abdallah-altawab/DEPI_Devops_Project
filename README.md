# Enterprise Cloud DevSecOps & GitOps Platform

[![CI/CD](https://github.com/abdallah-altawab/DEPI_Devops_Project/actions/workflows/ci.yml/badge.svg)](https://github.com/abdallah-altawab/DEPI_Devops_Project/actions/workflows/ci.yml)
![Python](https://img.shields.io/badge/Python-3.12-blue)
![FastAPI](https://img.shields.io/badge/FastAPI-0.165-009688)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-336791)
![Docker](https://img.shields.io/badge/Docker-multi--stage-2496ED)
![Terraform](https://img.shields.io/badge/Terraform-IaC-844FBA)
![Kubernetes](https://img.shields.io/badge/Kubernetes-Minikube-326CE5)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow)

Graduation project for the **Digital Egypt Pioneers Initiative (DEPI)** - DevOps Engineer track.

An end-to-end DevSecOps platform built around a real application: a **Physio Appointments API** (FastAPI + PostgreSQL) that is containerized, continuously integrated and security-scanned, provisioned as infrastructure-as-code, and deployed to Kubernetes. The project is structured in **8 phases**, each building on the previous one.

> **Zero-budget by design:** every phase runs entirely on a local machine (Windows + WSL2 + Docker Desktop). Instead of paid AWS infrastructure, Phase 4 uses Terraform with the Docker provider and LocalStack, and Phase 5 uses Minikube. All tooling, concepts, and workflows (IaC, CI/CD, DevSecOps, orchestration, GitOps) are identical to their cloud counterparts.

---

## Architecture Overview

```
                         ┌──────────────────────────────────────────────┐
                         │              GitHub Repository               │
                         │  app code · k8s manifests · terraform · CI   │
                         └───────────────┬──────────────────────────────┘
                                         │ push to main
                                         ▼
                         ┌──────────────────────────────────────────────┐
                         │         GitHub Actions CI/CD Pipeline        │
                         │  Gitleaks → pip-audit → Bandit → build →     │
                         │  pytest (10 tests) → Trivy → push to GHCR    │
                         └──────────────────────────────────────────────┘

   Local infrastructure (provisioned and orchestrated):

   Terraform (Docker provider)                Kubernetes (Minikube)
   ┌────────────────────────────┐             ┌────────────────────────────────┐
   │  docker_network physio-net │             │  namespace: physio             │
   │  docker_volume  db-data    │             │  ┌────────────┐  ┌───────────┐ │
   │  postgres:16  ─────────────┼─────────────┼─▶│ postgres   │◀─│ migrate   │ │
   │  physio-migrate (alembic)  │             │  │ + PVC 1Gi  │  │ Job       │ │
   │  physio-api    :8001       │             │  └────────────┘  └───────────┘ │
   └────────────────────────────┘             │  ┌────────────────────────┐    │
                                              │  │ physio-api (2 replicas)│    │
   AWS-syntax resources (LocalStack):         │  │ readiness /health/ready│    │
   S3 bucket + DynamoDB table via the         │  │ liveness  /health/live │    │
   official AWS provider, zero cost.          │  └───────────┬────────────┘    │
                                              │     NodePort 30001 / Ingress  │
                                              │     physio.local (NGINX)      │
                                              └────────────────────────────────┘
```

---

## Tech Stack

| Layer | Tools |
|---|---|
| Application | Python 3.12, FastAPI, SQLAlchemy 2, Pydantic, Uvicorn |
| Database | PostgreSQL 16, Alembic migrations |
| Containerization | Docker (multi-stage build, non-root user), Docker Compose |
| CI/CD | GitHub Actions, GHCR (image registry) |
| DevSecOps | Gitleaks, pip-audit, Bandit, Trivy |
| Testing | pytest (10 automated API tests, isolated test database) |
| Infrastructure as Code | Terraform (Docker provider + reusable module), LocalStack (AWS provider) |
| Orchestration | Kubernetes (Minikube), NGINX Ingress |
| Observability & resilience | Prometheus + Grafana + Alertmanager, Chaos Mesh |

---

## Project Structure

```
DEPI_Devops_Project/
├── app/                          # FastAPI application
│   ├── main.py                   # Appointments CRUD + /health/live + /health/ready
│   ├── database.py               # SQLAlchemy engine/session (DATABASE_URL env)
│   ├── models.py                 # Appointment model
│   └── schemas.py                # Pydantic schemas
├── alembic/                      # Database migrations
├── tests/                        # 10 pytest API tests (dedicated test DB)
├── .github/workflows/ci.yml      # CI/CD: security scans, tests, GHCR publish
├── Dockerfile                    # Multi-stage: builder / runtime / test
├── docker-compose.yml            # Local stack: db + migrate + api + tests
├── infra/terraform/
│   ├── docker/                   # Root module (Docker provider)
│   │   ├── modules/physio-stack/ # Reusable module: network, volume,
│   │   │                         #   postgres, migrate, api containers
│   │   └── terraform.tfvars.example
│   └── localstack/               # AWS provider against LocalStack (S3, DynamoDB)
├── k8s/                          # Kubernetes manifests (Minikube)
│   ├── namespace.yaml
│   ├── configmap.yaml            # Non-secret Postgres config
│   ├── secret.example.yaml       # Template only; real secret via kubectl
│   ├── postgres.yaml             # PVC + Deployment + Service
│   ├── migrate-job.yaml          # Alembic migrations as a Job
│   ├── api.yaml                  # API (2 replicas, probes) + NodePort Service
│   ├── ingress.yaml              # NGINX ingress (physio.local)
│   └── kustomization.yaml        # Resources managed by ArgoCD
├── argocd/
│   ├── application.yaml           # GitOps source and sync policy
│   └── README.md                  # ArgoCD installation notes
├── chaos/                         # Manual, local-only Chaos Mesh experiments
├── docs/
│   ├── phase-7-8-operations.md   # Monitoring and chaos setup guide
│   └── runbooks/                 # Alert response instructions
├── requirements.txt
└── .env.example
```

---

## The 8 Phases

| Phase | Title | Status | What was built |
|---|---|---|---|
| 1 | Application Development & Containerization | Done | FastAPI app with appointments CRUD, PostgreSQL 16, Alembic migrations, multi-stage Dockerfile, Docker Compose stack, 10 automated tests |
| 2 | CI/CD Pipeline | Done | GitHub Actions workflow: compose validation, image builds, automated tests, image publish to GHCR (`latest` + commit-SHA tags) on every push to main |
| 3 | DevSecOps | Done | Gitleaks (secrets), pip-audit (dependencies), Bandit (static analysis), Trivy (image scan, gates the pipeline on HIGH/CRITICAL), reports uploaded as artifacts |
| 4 | Infrastructure as Code | Done | Terraform root module + reusable `physio-stack` module (Docker provider): network, persistent volume, Postgres, migration container, API container. Variables, sensitive tfvars (git-ignored), outputs, committed lock file. AWS-syntax resources (S3, DynamoDB) via the official AWS provider against LocalStack |
| 5 | Container Orchestration | Done | Kubernetes on Minikube: namespace, ConfigMap/Secret strategy, Postgres with PVC, migrations as a Job, API Deployment (2 replicas) with readiness/liveness probes, NodePort Service, NGINX Ingress, scaling and self-healing |
| 6 | GitOps (ArgoCD) | In progress | ArgoCD Application for Minikube, automated sync from this feature branch, pruning and self-healing |
| 7 | Monitoring & Observability | In progress | FastAPI metrics endpoint, ServiceMonitor, starter Prometheus rules; install kube-prometheus-stack and create dashboards using `docs/phase-7-8-operations.md` |
| 8 | Alerting & Resilience | In progress | Starter alerts and a manual API pod-kill experiment; configure an Alertmanager receiver, run the experiment, capture evidence, and finish diagrams/runbooks |

---

## Prerequisites

- Windows with **WSL2 (Ubuntu)** and **Docker Desktop** (WSL integration enabled)
- **Terraform** >= 1.5 (`terraform version`)
- **kubectl**, **Minikube**, and **Helm** (`kubectl version --client`, `minikube version`, `helm version`)
- Git

> Work from the WSL native filesystem (`~/DEPI_Devops_Project`), not from `/mnt/<drive>`: builds and Terraform operations are much faster and more reliable there.

---

## Quickstart - Terraform path (Phase 4)

```bash
cd ~/DEPI_Devops_Project
docker compose down          # free port 8001 and avoid container name clashes

cd infra/terraform/docker
cp terraform.tfvars.example terraform.tfvars   # set a real password (never committed)

terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
```

Verify:

```bash
docker ps
curl http://localhost:8001/health/ready
# {"status":"ready","database":"connected"}

terraform plan               # expected: "No changes. Your infrastructure matches the configuration."
```

Tear down: `terraform destroy`

### LocalStack (AWS-syntax resources)

```bash
docker run -d --name localstack -p 4566:4566 localstack/localstack
cd ../localstack
terraform init && terraform apply

docker exec localstack awslocal s3 ls
docker exec localstack awslocal dynamodb list-tables
```

---

## Quickstart - Kubernetes path (Phase 5)

```bash
cd ~/DEPI_Devops_Project
minikube start --driver=docker
minikube image load physio-api:tf       # load the locally built image into the cluster
minikube addons enable ingress

kubectl apply -f k8s/namespace.yaml -f k8s/configmap.yaml
kubectl create secret generic physio-secret \
  --from-literal=POSTGRES_PASSWORD='<your-password>' -n physio

kubectl apply -f k8s/postgres.yaml
kubectl wait --for=condition=ready pod -l app=postgres -n physio --timeout=180s

kubectl apply -f k8s/migrate-job.yaml
kubectl wait --for=condition=complete job/physio-migrate -n physio --timeout=180s
kubectl logs -n physio job/physio-migrate

kubectl apply -f k8s/api.yaml -f k8s/ingress.yaml
kubectl get pods -n physio
```

Verify:

```bash
kubectl port-forward -n physio svc/physio-api 8001:8000 &
curl http://localhost:8001/health/ready
# {"status":"ready","database":"connected"}

# Through the ingress:
kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 8080:80 &
curl -H "Host: physio.local" http://localhost:8080/health/ready
```

Scaling and self-healing:

```bash
kubectl scale deployment physio-api -n physio --replicas=3
kubectl delete pod -n physio -l app=physio-api   # Kubernetes recreates them automatically
```

---

## Quickstart - GitOps path (Phase 6)

Start Minikube and install ArgoCD with Helm:

```bash
minikube start --driver=docker
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update
kubectl create namespace argocd
helm install argocd argo/argo-cd --namespace argocd
```

Create the database Secret out of band (never commit its value), and ensure the
`physio-api:tf` image is available to Minikube. Then register the application:

```bash
docker build -t physio-api:tf .
minikube image load physio-api:tf
kubectl create namespace physio --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic physio-secret -n physio \
  --from-literal=POSTGRES_PASSWORD='<your-password>'
kubectl apply -f argocd/application.yaml
kubectl get applications -n argocd
kubectl get pods -n physio
```

The Application watches `feature/phase6-argocd-salah` at `k8s/`, deploying to `physio`. Automated sync,
pruning, and self-healing are enabled. `k8s/kustomization.yaml` lists the
manifests ArgoCD manages; `secret.example.yaml` is deliberately excluded.

Verify self-healing by changing the API replica count and waiting for ArgoCD to
restore the Git value (2):

```bash
kubectl scale deployment physio-api -n physio --replicas=3
kubectl get deployment physio-api -n physio -w
```

The deployment should return to 2 replicas. Check sync status with
`kubectl get application physio -n argocd`.

---

## CI/CD Pipeline

Every push and pull request to `main` runs:

1. **Gitleaks** - secret scanning (full history)
2. **pip-audit** - dependency vulnerability scan
3. **Bandit** - Python static security analysis
4. **Docker Compose validation** and multi-stage image builds
5. **Automated tests** - 10 pytest tests against an isolated Postgres test database
6. **Trivy** - image vulnerability scan (HIGH/CRITICAL, gates the pipeline)
7. Security reports uploaded as build artifacts (30-day retention)
8. On pushes to `main`: image published to **GHCR** (`ghcr.io/abdallah-altawab/depi_devops_project`, tags `latest` and commit SHA)

---

## API Reference (summary)

| Method | Endpoint | Description |
|---|---|---|
| GET | `/` | Service info |
| GET | `/health/live` | Liveness probe |
| GET | `/health/ready` | Readiness probe (checks DB connectivity) |
| POST | `/api/v1/appointments` | Create appointment |
| GET | `/api/v1/appointments` | List appointments |
| GET | `/api/v1/appointments/{id}` | Get appointment |
| DELETE | `/api/v1/appointments/{id}` | Delete appointment |

---

## Team

<!-- Fill in team members and roles before submission -->
- **Abdallah Altawab** - CI/CD & App Development
- **Youssef Mohamed** - Infrastructure & Kubernetes (Terraform, Minikube)
- **Youssef Ibrahim** - [role]
- **Salah Elkashif** - [role]
- **Mahmoud Shaban** - [role]

Supervisor / Instructor: **Mohamed Rahim**

Digital Egypt Pioneers Initiative (DEPI) - DevOps Engineer track, 2026.

---

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
