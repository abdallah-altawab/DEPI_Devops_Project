# Physio API DevOps Platform

Physio API is a FastAPI appointment-management service backed by PostgreSQL.
It exposes appointment CRUD endpoints, liveness and database/schema readiness
checks, and Prometheus metrics. The repository supports two separate delivery
paths: a single-host Docker/Terraform stack and a Kubernetes/GitOps stack. They
must not manage the same resources at the same time.

This is an educational project. Use synthetic data only; the API has no
application authentication or authorization and is intended for local/internal
access.

## Contents

- [Technology](#technology)
- [Repository architecture](#repository-architecture)
- [Local development](#local-development)
- [CI/CD and image promotion](#cicd-and-image-promotion)
- [Kubernetes and Argo CD](#kubernetes-and-argo-cd)
- [Monitoring](#monitoring)
- [Security and limitations](#security-and-limitations)
- [Further documentation](#further-documentation)

## Technology

- Python 3.12, FastAPI, Uvicorn, SQLAlchemy, Psycopg, and Alembic.
- PostgreSQL 16 for application data.
- `prometheus-client` exposes `/metrics`; `/health/live` is process liveness
  and `/health/ready` verifies database connectivity and current Alembic heads.
- Docker multi-stage builds provide `runtime` and `test` targets.
- Docker Compose provides local database, migration, API, and test services.
- Terraform uses the pinned Docker provider to manage an optional single-host
  Docker stack.
- Kubernetes uses Kustomize. Argo CD tracks the local overlay.

## Repository architecture

```text
app/                         FastAPI application, database access, schemas, metrics
alembic/                     Database migration environment and revisions
tests/                       API, schema, readiness, settings, and K8s contract tests
Dockerfile                   runtime and test image targets
docker-compose.yml           Local PostgreSQL, migration, API, and test services
infra/terraform/docker/      Optional Terraform-managed Docker stack
k8s/                         Portable Kubernetes base resources
deploy/local/                Base plus local Ingress at physio.local
deploy/monitoring/           Local overlay plus ServiceMonitor and PrometheusRule
argocd/                      Argo CD Application and GitOps operating notes
.github/workflows/ci.yml     Validation, security scanning, GHCR, and GitOps automation
monitoring/                  Grafana dashboard JSON
chaos/                       Manual local PodChaos experiment
docs/                        Deployment, Terraform, operations, and runbook guides
```

The Kubernetes base includes the `physio` namespace, service accounts, scoped
RBAC, NetworkPolicies, PostgreSQL/PVC, migration Job, API Deployment and
Service, and HPA. The base deliberately excludes the optional Ingress and
Prometheus Operator custom resources. `deploy/local` adds the nginx Ingress;
`deploy/monitoring` adds monitoring resources on top of that overlay.

## Local development

### Python tests

Use an isolated environment and a disposable database URL. The test fixtures
refuse to run destructive setup unless the database name ends in `_test_db`.

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt -r requirements-test.txt
DATABASE_URL=sqlite:///./.validation_test_db \
  python -m pytest tests --cov=app --cov-fail-under=80
```

This validates application behavior with SQLite; it is not PostgreSQL or live
cluster certification.

### Docker Compose

The Compose API is published on `localhost:8001` and the container listens on
port 8000. Set local values from `.env.example`; never commit `.env` or real
credentials.

```bash
docker compose config --quiet
docker compose build api migrate tests
docker compose run --rm tests
docker compose up --build
```

The `migrate` service must complete before the API starts. Stop the stack with
`docker compose down` when finished; review the implications of removing the
named `postgres_data` volume before deleting anything.

Open the appointment interface at `http://localhost:8001/app`. It lists,
creates, edits, and deletes appointments through the existing API. The API root
and `/docs` remain available. The interface has no sign-in; keep the demo local
or internal and use synthetic data only.

To run the API with the local monitoring dashboard, start only the required
application and monitoring services:

```powershell
docker compose up --build -d api prometheus grafana
Invoke-RestMethod http://localhost:8001/health/live
Invoke-RestMethod http://localhost:8001/health/ready
```

Open [Grafana](http://localhost:3000/d/physio-api-overview/physio-api-overview)
and [Prometheus](http://localhost:9090/targets). Grafana provisions the
`Physio API | Service Overview` dashboard and Prometheus data source on startup.
The local Grafana login defaults to `admin` / `admin`; set
`GRAFANA_ADMIN_USER` and `GRAFANA_ADMIN_PASSWORD` in the local environment before
starting if you want different credentials. These ports are bound to loopback
for Prometheus and Grafana. Keep the unauthenticated API local/internal and use
synthetic data only.

Generate API traffic by calling the liveness or readiness endpoint. After the
next 15-second Prometheus scrape, request rate and latency panels should contain
data. The 5xx rate remains zero when requests exist and none failed; the
Kubernetes replica panel shows N/A in Compose.

### Appointment endpoints

| Method | Path | Behavior |
| --- | --- | --- |
| `POST` | `/api/v1/appointments` | Create an appointment |
| `GET` | `/api/v1/appointments` | List appointments |
| `GET` | `/api/v1/appointments/{id}` | Read one appointment |
| `PUT` | `/api/v1/appointments/{id}` | Replace editable appointment fields (`patient_name`, `appointment_at`, and `notes`) |
| `DELETE` | `/api/v1/appointments/{id}` | Delete an appointment |

`PUT` requires the same fields as creation. Appointment status is not changed
by this operation.

### Optional Terraform/Docker path

Terraform in `infra/terraform/docker` manages a separate Docker network,
PostgreSQL volume, runtime image, one-shot migration, and API container. The
default API host binding is `127.0.0.1:8001`. It is not an AWS or Kubernetes
provisioner. Follow [the Terraform validation guide](docs/terraform-validation.md)
for password handling, provider initialization, validation, tests, and a
reviewed plan. Do not run Terraform and Argo CD against the same workloads.

## CI/CD and image promotion

`.github/workflows/ci.yml` runs on pushes to `main`, pull requests targeting
`main`, and explicit `workflow_dispatch` runs.

| Job | Purpose | Dependencies / execution |
| --- | --- | --- |
| `Schema and deployment regression tests` | Isolated API/schema/readiness/settings tests and Kubernetes contract tests | Runs for validation events |
| `Build, Test and Security Scan` | Gitleaks, pip-audit, Bandit, Compose validation, Docker builds/tests, and Trivy | Runs for validation events |
| `Publish Docker Image` | Buildx `runtime` image and push to GHCR | Requires both validation jobs; push to `main` only |
| `Create GitOps Image Update PR` | Update the digest overlay and open/readiness-check the image PR | Requires publishing; push to `main` only |

Successful main-branch publishing uses:

```text
ghcr.io/abdallah-altawab/depi_devops_project:<full-commit-sha>
ghcr.io/abdallah-altawab/depi_devops_project@sha256:<digest>
```

The workflow may also publish the convenience `latest` tag, but Kubernetes
never deploys it. Buildx exposes the digest as a job output. The GitOps job
updates only `deploy/local/kustomization.yaml`, renders that overlay with
`kubectl kustomize`, and requires both API and migration images to resolve to
the same immutable digest.

The GitOps job uses the fixed `automation/update-image` branch, serializes
updates with workflow concurrency, rejects unrelated branch changes, and checks
that `main` still equals the source commit before pushing and before PR
readiness. It records a pre-dispatch timestamp, exact branch SHA, and unique
validation token. The token is passed to `workflow_dispatch` and used to find
the matching run; the polling loop also verifies workflow name, event, run
title, creation time, and `headSha`. `requested`, `queued`, `in_progress`,
`waiting`, and `pending` are treated as transient states; failures,
cancellation, API errors, unexpected states, or timeouts fail closed.

The workflow's `pull_request` trigger is the normal validation path for
ordinary pull requests. The GitOps job creates or updates its fixed-branch PR
with a GitHub App installation token, so the native pull-request workflow can
run and report PR-eligible checks. The PR remains a draft while the workflow
also waits for the explicitly dispatched validation run and the two native
checks (`Schema and deployment regression tests` and `Build, Test and Security
Scan`) on the exact PR head. It is marked ready only after the head SHA and
`main` freshness checks still match. A failed, cancelled, missing, or timed-out
validation leaves the PR as a draft and fails the update job; no merge is
performed automatically. GitHub attaches native `pull_request` check runs to
the synthetic merge ref, so the workflow queries that ref and accepts a check
only when its PR association still reports this exact head SHA.

The update job requires repository secrets `GH_APP_ID` and
`GH_APP_PRIVATE_KEY`. The installed GitHub App should be restricted to this
repository with only Contents: read and Pull requests: write permissions. If
those secrets are absent, the job fails before creating or updating a PR. The
update job's `GITHUB_TOKEN` additionally has Checks: read permission because it
polls native check runs; the App token is not used for Checks API polling. The
manual `workflow_dispatch` path remains validation-only: publishing and GitOps
promotion both require a push event on `main`, so a dispatch cannot publish an
image or start another promotion.

All GitHub Actions used by this workflow are pinned to full commit SHAs with
release comments. The Trivy scanner container is pinned separately to
`aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36`.
A GitHub merge queue is not currently supported; add a `merge_group` validation
trigger before enabling one. App authentication, workflow execution, GHCR
publishing, and Argo CD behavior still require live end-to-end testing.

## Kubernetes and Argo CD

### Kustomize overlays

The base is `k8s/`. The Argo CD source is the `deploy/local` overlay, which
includes the base and `deploy/local/ingress.yaml` (`physio.local`, nginx, path
`/`). The overlay's `images` entry replaces the base
`RELEASE_REQUIRED` guard with one GHCR digest for both the API Deployment and
migration Job.

Render the selected release without applying it:

```bash
kubectl kustomize deploy/local >/tmp/physio-rendered.yaml
```

For a disposable cluster with an appropriate StorageClass, CNI, Secret,
Ingress controller, and Metrics Server, the deployment guide describes the
reviewed server-side dry-run and release sequence. Do not apply manifests to a
shared cluster without checking the current context and image digest first.

### Argo CD Application

`argocd/application.yaml` configures:

- Application resource namespace: `argocd`
- Repository: `https://github.com/abdallah-altawab/DEPI_Devops_Project.git`
- Target revision: `main`
- Path: `deploy/local`
- Destination: `https://kubernetes.default.svc`, namespace `physio`
- `CreateNamespace=true` and `RespectIgnoreDifferences=true`
- Replica differences for `physio-api` ignored because the HPA owns replicas

Automated sync, pruning, and self-healing are enabled in the Application
manifest. Argo CD watches `main` at `deploy/local`, automatically reconciles
Git changes, self-heals live drift, and prunes resources removed from the
desired manifests. `CreateNamespace=true` and `RespectIgnoreDifferences=true`
remain enabled, and HPA-owned API replicas remain ignored. The migration Job is
an Argo Sync hook at wave `-1`; the API is wave `0`, and HPA/Ingress are later
resources. Do not selective-sync the API because that bypasses hook execution.

Prune can delete live resources removed from Git, including database-related
objects, PVCs, Secrets, or namespace-scoped resources. Review such changes
before merging. A disposable test Application—not the production `deploy/local`
overlay—should be used for prune acceptance. Automated sync, self-heal, and
prune are configured locally but have not been tested against a live cluster.

Argo CD observes a digest only after the image-update PR is merged into `main`.
Local unpushed changes are not an Argo CD source.

For operational status and rollback procedures, see
[the Argo CD operations notes](argocd/README.md). Git revert through the normal
PR process is the preferred permanent rollback; an Argo CD history rollback is
temporary and requires automated sync to be disabled first.

### Image and secret safety

Create `physio-secret` outside Git with the PostgreSQL password. The committed
`k8s/secret.example.yaml` is an example only. The public GHCR image still must
be pinned by digest; private registries additionally require a pull Secret.
Never commit credentials, kubeconfigs, Terraform state, plans, or `.env` files.

## Monitoring

The API exposes Prometheus metrics at `/metrics` on the named HTTP port 8000.
`deploy/monitoring` contains a `ServiceMonitor` and `PrometheusRule`; it
requires Prometheus Operator CRDs and selectors matching the Helm release label
`release: monitoring`. The alert rules cover an unavailable target, fewer than
two available replicas, high 5xx ratio, and p95 latency above one second.

`monitoring/physio-api-dashboard.json` is a Grafana dashboard for request rate,
5xx ratio, p95 latency, and available replicas. Metrics Server is separate from
Prometheus and is required for the CPU-based HPA (minimum 2, maximum 5 replicas,
70% target, 300-second scale-down stabilization).

## Security and limitations

- Runtime API and migration containers run as non-root UID 10001 with a
  read-only root filesystem, dropped capabilities, RuntimeDefault seccomp, and
  disabled service-account token mounting.
- NetworkPolicies require an enforcing CNI; their presence alone does not prove
  traffic is restricted.
- Application service accounts have no Kubernetes API permissions. PostgreSQL
  is a single replica with a PVC, not a highly available or backup system.
- The readiness gate rejects an image whose Alembic heads do not match the
  database. Rolling back an image does not automatically roll back the schema.
- The workflow's source-SHA checks and concurrency do not close the race after
  the final check and before a human merges a PR.
- Manually dispatched validation checks do not satisfy PR required status checks
  merely because they ran on the PR head. The App-created GitOps PR now gets
  native `pull_request` checks, but GitHub branch protection/rulesets still
  need to require both validation checks, require branches to be up to date,
  block force pushes and deletion, and restrict bypass permissions. These
  settings are GitHub-side prerequisites and are not configured by this
  repository. A merge queue is optional additional protection.
- Repository-level rendering and tests do not prove a live deployment works.

## Further documentation

- [Kubernetes deployment and acceptance runbook](docs/kubernetes-deployment.md)
- [Terraform/Docker validation guide](docs/terraform-validation.md)
- [Deployment architecture and acceptance evidence](docs/deployment-architecture.md)
- [Argo CD and GitOps details](argocd/README.md)
- [Operations and monitoring guide](docs/phase-7-8-operations.md)
- [Physio API runbook](docs/runbooks/physio-api.md)

