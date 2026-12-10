# Phase 7 and 8: local operations guide

Use `docs/kubernetes-deployment.md` for the current base/local/monitoring overlay
release sequence. Monitoring CRDs are no longer required by the base. Select
the monitoring overlay only after installing them. Historical references below
to the entire `k8s/` directory should not be used as a release shortcut.

This guide targets Minikube. Install the chart first so its CRDs exist before
ArgoCD applies the ServiceMonitor and rules from `k8s/`. Record the selected
chart version for reproducibility.

## Phase 7 — monitoring

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm search repo prometheus-community/kube-prometheus-stack -l

# Replace with the reviewed chart version selected by the team.
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace \
  --version <CHART_VERSION>
```

The application exposes `/metrics`; `k8s/service-monitor.yaml` selects the
`physio-api` Service and scrapes its named `http` port. The ServiceMonitor and
PrometheusRule use `release: monitoring`, which must match the Prometheus
selectors created by the Helm release. Update these labels if the release name
changes, and verify selector settings before syncing ArgoCD.

```bash
kubectl get servicemonitor,prometheusrule -n physio
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
```

Because ArgoCD owns the `k8s/` resources, let the Application auto-sync after
the monitoring CRDs are installed. Check `kubectl get application physio -n
argocd` and confirm it is Synced/Healthy. Use `kubectl apply -k k8s/` only for a
cluster that is not yet managed by ArgoCD.

Open `http://localhost:9090`, check **Status → Targets**, and confirm the API
target is UP. In another terminal, open Grafana:

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
kubectl get secrets -n monitoring
```

Use the password Secret created by the chart; never commit credentials. Import
`monitoring/physio-api-dashboard.json` in Grafana and select the Prometheus data
source. The dashboard shows request rate, 5xx ratio, p95 latency, and available
replicas. Keep these services local/internal.

## Phase 8 — alerts and recovery

`k8s/prometheus-rules.yaml` defines starter alerts for a missing/unavailable
API target, fewer than two available API replicas, high 5xx ratio, and p95
latency over one second. Tune thresholds after collecting a baseline. Add an
Alertmanager receiver using a Kubernetes Secret for tokens or passwords and
verify delivery with a controlled test alert.

Before chaos testing, confirm the context is Minikube, both API replicas are
healthy, monitoring works, and no migration or database maintenance is active.

```bash
helm repo add chaos-mesh https://charts.chaos-mesh.org
helm repo update
helm upgrade --install chaos-mesh chaos-mesh/chaos-mesh \
  --namespace chaos-mesh --create-namespace

kubectl apply -f chaos/physio-api-pod-kill.yaml
kubectl get pods -n physio -w
# After recording recovery and alert behavior:
kubectl delete -f chaos/physio-api-pod-kill.yaml
```

Pass criteria: Deployment returns to two ready API replicas, the surviving pod
continues to serve requests, Prometheus reflects interruption/recovery, the
notification arrives once, and the alert resolves. Record recovery time and
failed requests. The chaos manifest is deliberately not in
`k8s/kustomization.yaml`; apply it manually only to the local test cluster.

PostgreSQL is a single replica. An interruption can make requests fail until
the database recovers; this does not prove backup or disaster recovery. Do not
delete or replace its PVC as part of a chaos experiment.

## Evidence to capture

- Successful CI run and immutable image tag deployed.
- ArgoCD Application `Synced` and `Healthy` after the manifest change.
- Prometheus target UP and API/Kubernetes dashboards with data.
- A delivered test notification and its matching resolved alert.
- Chaos timestamps, ready replica count, request impact, and recovery time.
- Updated architecture diagram and `docs/runbooks/physio-api.md`.
