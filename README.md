# DEPI DevSecOps & GitOps Platform

FastAPI appointment API + PostgreSQL, packaged with Docker and delivered using GitHub Actions, Terraform, Kubernetes and ArgoCD. This is an educational team project; use synthetic data and internal/local access, not real patient records.

## Start here: a fresh teammate clone

Run commands from Ubuntu/Linux (including Ubuntu on WSL2). Prerequisites are Git, Docker with a reachable Linux engine, and internet access for dependencies/images. Kubernetes additionally requires kubectl, an existing cluster, policy-enforcing CNI, working dynamic storage, and Metrics Server. Ingress and monitoring have separate prerequisites.

1. Clone this repository and choose **one** deployment path below.
2. Read its current guide before creating resources; do not import existing personal databases or delete volumes to fix startup.
3. Supply local Secrets and review the selected image release. Passwords, tokens, Terraform state/plan files and kubeconfigs never belong in Git.
4. Verify using the documented positive **and negative** tests. A YAML file is not proof of a running deployment.

### Path A — Terraform with Docker

[Terraform validation and execution](docs/terraform-validation.md)

Terraform owns the Docker application stack. PostgreSQL must become healthy, the one-shot Alembic migration must complete with exit code zero, then API startup may proceed. Review every plan before applying. This path is separate from Kubernetes and does not provision AWS.

### Path B — Kubernetes and GitOps

[Team Kubernetes deployment guide](docs/kubernetes-deployment.md)

Publish the changed application through CI first, then select a **published GHCR image digest** for both API and migration in the overlay. `RELEASE_REQUIRED` is a deliberate setup guard, not a usable release. For private images configure a pull Secret before syncing. ArgoCD must point to the branch containing these files; local unpushed changes cannot be deployed by ArgoCD.

The base under `k8s/` does not require ingress or Prometheus CRDs. The local overlay adds the local ingress hostname. The monitoring overlay additionally requires the monitoring chart CRDs and correct selectors. Follow the release order in the guide; plain `kubectl apply -k` does not execute Argo sync waves.

## Architecture

```mermaid
flowchart LR
    Developer --> GitHub
    GitHub --> CI[Tests and security scans]
    CI --> GHCR[Published runtime image]
    GHCR --> Release[Pin one digest for API and migration]
    Release --> GitOps[Git deployment configuration]
    GitOps --> ArgoCD
    ArgoCD --> DB[PostgreSQL healthy]
    DB --> Migration[Migration succeeds]
    Migration --> API[API schema readiness]
    API --> Service[Service and optional Ingress]
    MetricsServer[Metrics Server] --> HPA
    HPA --> API
    API --> Prometheus
    Prometheus --> Grafana
    Prometheus --> Alertmanager
```

[Ownership, limitations and acceptance evidence](docs/deployment-architecture.md) explains the independent Terraform path, backward-compatible migrations, RBAC, NetworkPolicies, persistence and pending runtime checks. API liveness is independent from database/schema readiness. Existing API replicas during an upgrade require backward-compatible database changes; incompatible changes need maintenance mode.

## Tests

Use Python 3.12 and an isolated virtualenv. Install `requirements.txt` and `requirements-test.txt`. For a disposable local SQLite check (not PostgreSQL certification):

```bash
export DATABASE_URL=sqlite:///./.validation_test_db
python -m pytest tests --cov=app --cov-fail-under=80
```

Tests refuse destructive database setup unless the database name ends in `_test_db`. The Docker Compose `tests` service already points at a dedicated test database; use that for the real PostgreSQL API/migration integration checks once Docker is running. Never override it with an application database URL.

CI runs API/schema tests, Kubernetes contract checks, Docker tests and security scanners before publishing. Terraform validation procedures/results are in its guide. No live HPA or NetworkPolicy result is claimed without recorded cluster evidence.

## Monitoring and resilience

- [Operations guide](docs/phase-7-8-operations.md)
- [API runbook](docs/runbooks/physio-api.md)
- Dashboard: `monitoring/physio-api-dashboard.json`
- Manual chaos experiment: `chaos/physio-api-pod-kill.yaml` (never applied automatically).

Single-instance PostgreSQL is not highly available. A PVC is not a backup. Kubernetes RBAC does not provide application-user authentication. See the acceptance matrix before calling this deployment verified.
