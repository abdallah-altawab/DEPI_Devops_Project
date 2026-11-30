# Enterprise Cloud DevSecOps & GitOps Platform

[![CI/CD](https://github.com/abdallah-altawab/DEPI_Devops_Project/actions/workflows/ci.yml/badge.svg)](https://github.com/abdallah-altawab/DEPI_Devops_Project/actions/workflows/ci.yml)
![Python](https://img.shields.io/badge/Python-3.12-blue)
![FastAPI](https://img.shields.io/badge/FastAPI-0.165-009688)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-336791)
![Docker](https://img.shields.io/badge/Docker-multi--stage-2496ED)
![Terraform](https://img.shields.io/badge/Terraform-IaC-844FBA)
![Kubernetes](https://img.shields.io/badge/Kubernetes-Minikube-326CE5)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow)

Graduation project for the **Digital Egypt Pioneers Initiative (DEPI)** — DevOps Engineer track.

This repository demonstrates an end-to-end DevSecOps and GitOps workflow around a **Physio Appointments API**. The application is built with FastAPI and PostgreSQL. Docker packages it, GitHub Actions builds/tests/scans it, Terraform provisions a local Docker stack, Kubernetes runs it on Minikube, and ArgoCD reconciles Kubernetes manifests from Git. Monitoring, alert rules, and a controlled chaos experiment are provided for Phases 7 and 8.

> **Environment and scope:** this is a zero-budget local lab for Windows, WSL2/Ubuntu, Docker Desktop, and Minikube. Terraform currently uses the Docker provider; this repository does not provision AWS resources. A previous README described LocalStack resources, but there is no LocalStack Terraform directory in the current repository.

---

## Current status

A configuration file does not prove that a chart or cluster is currently running. The table distinguishes repository implementation from work still needed to verify runtime behavior.

| Phase | Status | What exists / what remains |
|---|---|---|
| 1 — Application and containers | Implemented | FastAPI CRUD API, PostgreSQL, Alembic migrations, Dockerfile, Compose stack, API tests. |
| 2 — CI/CD | Workflow implemented | GitHub Actions builds/tests; on successful pushes to main, publishes GHCR image tags. Check Actions for run status. |
| 3 — DevSecOps | Workflow implemented | Gitleaks, pip-audit, Bandit, Trivy scans. |
| 4 — Infrastructure as Code | Local implementation | Terraform Docker provider module creates network, volume, Postgres, migration, and API containers. No AWS resources or remote Terraform backend are configured. |
| 5 — Kubernetes | Core manifests implemented | API, PostgreSQL, PVC, migration Job, probes, Service, Ingress. No HPA or database high availability is configured. |
| 6 — GitOps | Partial | ArgoCD Application enables automated sync, prune, and self-heal. It watches feature/phase6-argocd-salah; Kubernetes still uses local image physio-api:tf. CI-to-GitOps image promotion is not automated. |
| 7 — Monitoring and observability | Config files added; runtime pending | API /metrics, ServiceMonitor, starter PrometheusRule, Grafana dashboard JSON. Install the monitoring chart and verify targets/dashboards on Minikube. |
| 8 — Alerting and resilience | Starter files added; runtime pending | Alert rules, manual API Pod-kill experiment, runbook. Configure a notification receiver, run the experiment locally, and record evidence. |

---

## Architecture

The architecture is drawn **left to right**. The Terraform Docker path is separate from the Kubernetes/GitOps path. The dashed GHCR-to-Kubernetes edge is a known integration gap: the current manifest still references a local Minikube image.

```mermaid
flowchart LR
    Dev[Developer] --> Git[GitHub Repository]
    Git --> CI[GitHub Actions<br/>Gitleaks · pip-audit · Bandit<br/>Build · pytest · Trivy]
    CI -->|Push on main| GHCR[GHCR<br/>latest + commit SHA]
    Git -->|Kubernetes manifests| Argo[ArgoCD]
    Argo -->|Sync desired state| K8s[Kubernetes / Minikube]
    GHCR -.->|Image promotion<br/>manual / pending| K8s

    subgraph Cluster[Minikube Cluster]
      direction LR
      API[Physio API<br/>2 replicas · /metrics]
      DB[(PostgreSQL<br/>PVC)]
      Svc[Service + Ingress]
      API --> Svc
      API --> DB
      Prom[Prometheus]
      Graf[Grafana]
      AM[Alertmanager<br/>receiver setup pending]
      API -->|ServiceMonitor scrape| Prom
      Prom --> Graf
      Prom --> AM
      Chaos[Chaos Mesh<br/>manual PodChaos]
      Chaos -.->|test only| API
    end

    TF[Terraform Docker provider] --> Docker[Local Docker Stack]
    Docker --> LocalAPI[API :8001 + Postgres]
    style GHCR fill:#dbeafe,stroke:#3972b7
    style K8s fill:#e7f5ee,stroke:#30805a
    style TF fill:#fff2d7,stroke:#bd7a1e
```

### What happens during a change

1. A developer pushes code or opens a pull request targeting main.
2. GitHub Actions scans secrets, Python dependencies, and source code; builds Docker images; runs the API tests; and scans the API image.
3. On a successful push to main, a separate job publishes the runtime image to GHCR.
4. ArgoCD watches the configured Git branch and applies Kubernetes manifests.
5. In the local Minikube path, the API image is currently built and loaded manually as physio-api:tf. The GHCR image is not yet promoted automatically into the manifest.
6. Prometheus scrapes the API metrics endpoint; Grafana displays them. Prometheus rules create alerts; Alertmanager needs a configured receiver to send notifications.

---

## Technology stack

| Area | Tools |
|---|---|
| Application | Python 3.12, FastAPI, SQLAlchemy 2, Pydantic, Uvicorn |
| Database and schema | PostgreSQL 16, Alembic |
| Containers | Docker multi-stage build, non-root runtime user, Docker Compose |
| CI/CD and registry | GitHub Actions, GitHub Container Registry |
| Security scans | Gitleaks, pip-audit, Bandit, Trivy |
| Tests | pytest with an isolated Compose test database |
| Infrastructure as Code | Terraform Docker provider and reusable physio-stack module |
| Orchestration | Kubernetes on Minikube, Kustomize, NGINX Ingress |
| GitOps | ArgoCD automated sync, prune, and self-heal |
| Observability | Prometheus Python client, kube-prometheus-stack, Grafana |
| Resilience | Prometheus alert rules, Alertmanager receiver pending, Chaos Mesh |

---

## Repository layout

    DEPI_Devops_Project/
    ├── app/                         # FastAPI application and metrics
    ├── alembic/                     # Database migrations
    ├── tests/                       # API tests
    ├── .github/workflows/ci.yml     # Build, test, scan, GHCR publish
    ├── Dockerfile                   # Builder, runtime, and test stages
    ├── docker-compose.yml           # Local API, database, migrations, tests
    ├── infra/terraform/docker/      # Terraform root and reusable module
    ├── k8s/
    │   ├── api.yaml                 # API Deployment, probes, Service
    │   ├── postgres.yaml            # PostgreSQL Deployment, Service, PVC
    │   ├── migrate-job.yaml         # Alembic migration Job
    │   ├── configmap.yaml           # Non-secret database settings
    │   ├── secret.example.yaml      # Example only; never use real credentials here
    │   ├── service-monitor.yaml     # Prometheus Operator scrape target
    │   ├── prometheus-rules.yaml    # Starter application alerts
    │   └── kustomization.yaml       # ArgoCD-managed Kubernetes resources
    ├── argocd/
    │   ├── application.yaml         # Git source, branch, path, sync policy
    │   └── README.md
    ├── monitoring/
    │   └── physio-api-dashboard.json
    ├── chaos/
    │   └── physio-api-pod-kill.yaml # Manual local-only experiment
    ├── docs/
    │   ├── phase-7-8-operations.md
    │   └── runbooks/physio-api.md
    ├── requirements.txt
    └── .env.example

---

## Application API

| Method | Endpoint | Purpose |
|---|---|---|
| GET | / | Service information |
| GET | /health/live | Liveness check for the API process |
| GET | /health/ready | Readiness check, including PostgreSQL connectivity |
| GET | /metrics | Prometheus process and HTTP metrics |
| POST | /api/v1/appointments | Create appointment |
| GET | /api/v1/appointments | List appointments |
| GET | /api/v1/appointments/{appointment_id} | Retrieve appointment |
| DELETE | /api/v1/appointments/{appointment_id} | Delete appointment |
| GET | /docs | FastAPI Swagger UI |

---

## Prerequisites

### Docker Compose path

- Docker Desktop with Docker Compose v2
- Git
- Optional: WSL2/Ubuntu on Windows

### Kubernetes, GitOps, and monitoring path

- Docker Desktop with WSL integration enabled
- Minikube
- kubectl
- Helm 3
- Git

### Terraform path

- Terraform 1.5 or later
- Docker Desktop

Check your tools:

    docker version
    docker compose version
    minikube version
    kubectl version --client
    helm version
    terraform version

> On Windows, run builds from the WSL Linux filesystem (for example, ~/DEPI_Devops_Project) for better performance. The current D: checkout is visible in WSL under /mnt/d/, but cloning into the WSL home directory is preferable for repeated builds.

---

## Option A — Run the application with Docker Compose

This is the fastest way to run the API and PostgreSQL. It does not run Kubernetes, ArgoCD, Prometheus, Grafana, or Chaos Mesh.

From the repository root:

    cp .env.example .env

Edit .env: replace POSTGRES_PASSWORD=replace_me with a local password and use the same password in DATABASE_URL. Keep the database hostname as db; Docker Compose resolves that name inside its network. Do not commit .env.

Start the database, migration, and API services:

    docker compose up --build -d db migrate api
    docker compose ps
    curl http://localhost:8001/health/ready
    curl http://localhost:8001/metrics

Open http://localhost:8001/docs for Swagger UI.

Stop the stack while keeping its database volume:

    docker compose down

The Compose file also defines tests and test-db. GitHub Actions builds and runs those services in its CI job.

---

## Option B — Full Kubernetes, GitOps, and monitoring path

Run these commands from WSL/Linux Bash. Adjust Minikube CPU and memory to your host.

### 1. Start Minikube

    minikube start --driver=docker --cpus=4 --memory=8192
    minikube addons enable ingress
    kubectl config current-context

### 2. Build and load the local API image

The current Kubernetes manifest uses the local image name physio-api:tf and imagePullPolicy IfNotPresent.

    docker build -t physio-api:tf .
    minikube image load physio-api:tf

Repeat the build/load commands after changing the application if Minikube should run the new local version.

### 3. Create the namespace and database Secret

Use a real local password. Never commit it or place it in secret.example.yaml.

    kubectl apply -f k8s/namespace.yaml
    kubectl create secret generic physio-secret -n physio \
      --from-literal=POSTGRES_PASSWORD='your-local-password'

This is an initial bootstrap command. If the Secret already exists, do not expect kubectl create to overwrite it.

### 4. Install the monitoring stack before syncing its custom resources

The ServiceMonitor and PrometheusRule are Kubernetes custom resources. Install kube-prometheus-stack first so the Prometheus Operator CRDs exist:

    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
    helm repo update
    helm search repo prometheus-community/kube-prometheus-stack -l

    helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
      --namespace monitoring --create-namespace

For reproducible installs, select and record a chart version, then add --version CHART_VERSION to the Helm command. The ServiceMonitor and PrometheusRule in this repository use release: monitoring; if you change the release name, update the labels and verify Prometheus selectors.

Verify the custom resource definitions:

    kubectl get crd servicemonitors.monitoring.coreos.com
    kubectl get crd prometheusrules.monitoring.coreos.com

### 5. Install ArgoCD and register the app

    helm repo add argo https://argoproj.github.io/argo-helm
    helm repo update
    kubectl create namespace argocd
    helm upgrade --install argocd argo/argo-cd --namespace argocd

    kubectl apply -f argocd/application.yaml
    kubectl get applications -n argocd
    kubectl get pods -n physio

The current Application watches the repository branch feature/phase6-argocd-salah, path k8s/, and destination namespace physio. It enables automated sync, pruning, and self-heal.

**Git branch requirement:** ArgoCD reads the remote branch in application.yaml. Local uncommitted changes are invisible to it. Push reviewed changes to the watched branch, or change targetRevision to the branch selected for deployment and push that Application change. Do not treat main, EngJoe, and the Phase 6 feature branch as the same source.

Check the application until it reports Synced and Healthy:

    kubectl get application physio -n argocd

When needed, the ArgoCD CLI can request a manual sync:

    argocd app sync physio

### 6. Open the API, Prometheus, and Grafana

Keep each port-forward command running in a separate terminal:

    kubectl port-forward -n physio svc/physio-api 8001:8000

    kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090

    kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80

| Local URL | What to check |
|---|---|
| http://localhost:8001/docs | Swagger UI |
| http://localhost:8001/health/ready | API and database readiness |
| http://localhost:8001/metrics | API metrics output |
| http://localhost:9090/targets | Prometheus scrape target; physio-api should be UP |
| http://localhost:3000 | Grafana dashboards |

In Grafana, import monitoring/physio-api-dashboard.json and select the Prometheus datasource. Retrieve credentials from the Helm-created Kubernetes Secret; do not assume a default password or commit the secret.

---

## Phase 7 — Monitoring and observability

The FastAPI application exports:

- physio_http_requests_total: cumulative HTTP request count labeled by method, route template, and status.
- physio_http_request_duration_seconds: request duration histogram labeled by method and route template.
- Default process metrics from the Prometheus Python client.

The route label uses a route template, not a raw URL containing appointment IDs. This avoids high-cardinality time series. Do not include patient data, appointment IDs, or credentials in metric labels.

The scrape and dashboard path is:

1. The API exposes /metrics.
2. The Kubernetes Service has label app: physio-api and a named http port.
3. k8s/service-monitor.yaml tells Prometheus where and how often to scrape.
4. Prometheus stores time series and evaluates alert rules.
5. Grafana queries Prometheus for dashboards.

The ServiceMonitor needs a matching Prometheus selector; its release: monitoring label assumes the Helm release is named monitoring. Install the monitoring chart before ArgoCD applies these custom resources.

The dashboard includes request rate, 5xx ratio, p95 latency, and available replicas. It only displays live values after the chart is installed, the application is running, and Prometheus has discovered the API target. Grafana and Prometheus are exposed locally through port-forward; this repository does not publish them on a public Ingress.

---

## Phase 8 — Alerting, self-healing, and chaos

### Starter alerts

k8s/prometheus-rules.yaml contains rules for:

- Missing or unavailable API scrape target.
- Fewer than two available API replicas.
- HTTP 5xx ratio above 5%.
- p95 latency above one second.

These are starter thresholds, not agreed production SLOs. Review them after measuring a baseline.

### Alertmanager receiver

Prometheus alert rules are present, but a notification destination is not configured. Select a team receiver (email, chat, or webhook), store credentials in a Kubernetes Secret, configure Alertmanager routing, and send a controlled test alert. Never commit tokens or passwords.

### Self-healing responsibilities

| Component | Responsibility | Limitation |
|---|---|---|
| Deployment/ReplicaSet | Recreates a terminated API Pod and maintains the desired replica count. | Does not fix application bugs or recover deleted database contents. |
| Readiness probe | Removes an unready Pod from Service endpoints. | Does not restart that Pod by itself. |
| Liveness probe | Restarts a container after repeated liveness failures. | Does not repair bad configuration or persistent dependency failures. |
| ArgoCD self-heal | Restores live Kubernetes resources to their Git desired state. | Does not restore database data. |
| Prometheus and Alertmanager | Detects and routes alerts to a configured receiver. | An alert is not an automatic repair. |

### Manual Chaos Mesh API Pod-kill

chaos/physio-api-pod-kill.yaml is intentionally excluded from k8s/kustomization.yaml. It must be applied manually and only to a local test Cluster. See the [Chaos Mesh PodChaos guide](https://chaos-mesh.org/docs/simulate-pod-chaos-on-kubernetes/).

Install Chaos Mesh:

    helm repo add chaos-mesh https://charts.chaos-mesh.org
    helm repo update
    helm upgrade --install chaos-mesh chaos-mesh/chaos-mesh \
      --namespace chaos-mesh --create-namespace

Before running the experiment, verify that the Kubernetes context is Minikube, both API replicas are healthy, monitoring works, and no database migration or maintenance is active.

Run and observe:

    kubectl apply -f chaos/physio-api-pod-kill.yaml
    kubectl get pods -n physio -w

After recording the result, stop the experiment:

    kubectl delete -f chaos/physio-api-pod-kill.yaml

Pass criteria: the Deployment creates a replacement Pod, two API replicas return to Ready, the surviving replica continues serving traffic, Prometheus reflects the interruption/recovery, the configured notification arrives once, and the alert resolves. Record recovery time and failed requests.

PostgreSQL runs as a single replica on a PVC. This API Pod-kill test does not prove database high availability, backup, or disaster recovery. Do not delete or replace the PostgreSQL PVC during a chaos experiment.

### Operational documentation and evidence

- docs/phase-7-8-operations.md: Helm install and local operations guide.
- docs/runbooks/physio-api.md: investigation and recovery steps for API alerts.
- Capture a successful CI run and the immutable image tag used by the Cluster.
- Capture ArgoCD Synced/Healthy status and a Prometheus target in UP state.
- Capture Grafana dashboards with data and a delivered test notification.
- Record Chaos experiment time, replica recovery, request impact, and the alert resolution.
- Add final architecture diagrams and project limitations to the submission.

---

## Option C — Terraform Docker-provider path

Terraform provisions a local Docker stack. Do not run it alongside Compose if port 8001 or Docker resource names conflict.

    cd infra/terraform/docker
    cp terraform.tfvars.example terraform.tfvars

Edit terraform.tfvars and set a local Postgres password. The file is git-ignored; never commit it. Then run:

    terraform init
    terraform fmt -recursive
    terraform validate
    terraform plan
    terraform apply

Verify the API:

    docker ps
    curl http://localhost:8001/health/ready

Tear down resources from this Terraform stack only when intended:

    terraform destroy

Terraform uses the default local state backend. State is not shared or centrally locked for team use. The repository currently has no infra/terraform/localstack module; there is no LocalStack S3/DynamoDB implementation to run.

---

## CI/CD workflow details

The workflow file is .github/workflows/ci.yml. For pushes and pull requests targeting main, it:

1. Checks out the full Git history and runs Gitleaks.
2. Runs pip-audit against requirements.txt.
3. Runs Bandit against app/.
4. Validates Docker Compose configuration.
5. Builds API, migration, and test images.
6. Runs pytest against the isolated Compose test database.
7. Scans the physio-api:ci image with Trivy for HIGH/CRITICAL vulnerabilities.
8. Uploads available security reports as artifacts.

On a successful push to main, another job publishes the runtime image to:

    ghcr.io/abdallah-altawab/depi_devops_project

The tags include latest and a commit-SHA tag. The current Kubernetes manifest still uses physio-api:tf, so GHCR publication does not yet automatically deploy that image. Align the ArgoCD branch and immutable image promotion before describing the workflow as fully automated end-to-end delivery.

---

## Troubleshooting

### API Pod is ImagePullBackOff

The current Kubernetes path expects the local image:

    docker build -t physio-api:tf .
    minikube image load physio-api:tf
    kubectl describe pod -n physio <pod-name>

### API Pod is running but not Ready

Check PostgreSQL, its PVC, the Secret, migration Job, and API logs:

    kubectl get pods,jobs,pvc -n physio
    kubectl logs -n physio job/physio-migrate
    kubectl logs -n physio deployment/physio-api --all-containers=true

The API readiness endpoint checks PostgreSQL connectivity. The Secret physio-secret must exist.

### Prometheus has no API target

Check that:

- kube-prometheus-stack and the ServiceMonitor CRD are installed.
- The physio-api Service has label app: physio-api.
- The Service port is named http.
- Prometheus selects the ServiceMonitor label release: monitoring.
- ArgoCD is Synced/Healthy.
- /metrics responds through the API port-forward.

### ArgoCD cannot apply ServiceMonitor or PrometheusRule

Install kube-prometheus-stack first so the CRDs exist, then allow ArgoCD to sync again. Review the Application status and events.

### Alerts fire but no notification arrives

Alert rules and external notification delivery are separate. Configure an Alertmanager receiver and route, store credentials in a Secret, and test the destination.

### Minikube is under resource pressure

Check node/Pod status and set CPU/memory according to the host. If adding HPA later, enable metrics-server and define resource requests; this repository does not currently configure HPA.

---

## Cleanup

Stop Compose and keep its persistent volume:

    docker compose down

Stop Minikube while retaining its local Cluster state:

    minikube stop

Only delete Cluster state or persistent data when intentionally removing it. Do not destroy a Terraform stack whose resources/data you need.

---

## Team

<!-- Fill in team members and roles before submission -->
- **Abdallah Altawab** — CI/CD & App Development
- **Youssef Mohamed** — Infrastructure & Kubernetes (Terraform, Minikube)
- **Youssef Ibrahim** — [role]
- **Salah Elkashif** — [role]
- **Mahmoud Shaban** — [role]

Supervisor / Instructor: **Mohamed Rahim**

Digital Egypt Pioneers Initiative (DEPI) — DevOps Engineer track, 2026.

---

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE).
