# Portable Kubernetes deployment and acceptance runbook

## Scope and architecture

These are team-portable manifests, not a claim of public hosting or production
high availability. Every teammate needs a compatible Linux/WSL2 Docker setup,
Git, kubectl with Kustomize, and a Kubernetes cluster. PostgreSQL remains a single
replica with persistent storage; back up and test restore before real data.
Terraform/Docker is a separate single-host path. Do not let Terraform and ArgoCD
manage the same Kubernetes workloads.

- `k8s/`: portable base, ClusterIP API, no Ingress/monitoring CRD requirement.
- `deploy/local`: base plus nginx Ingress at `physio.local`.
- `deploy/monitoring`: local overlay plus ServiceMonitor/PrometheusRule.
- `k8s/bootstrap/metrics-server`: explicitly pinned upstream Metrics Server.
- `argocd/application.yaml`: main branch, local overlay, HPA replicas ignored.

Use Ubuntu/WSL2 for documented commands. Run from repository root. Keep the
repository and Kubernetes credentials in the Linux home filesystem where possible.
All examples target an isolated disposable test cluster, never an unverified context.
Do not create another cluster if the existing one contains important data.

## Prerequisites and clean-clone bootstrap

1. Record `git rev-parse HEAD`, `kubectl version`, `minikube version`, Docker
   server version, available CPU/RAM/disk, and `kubectl config current-context`.
   Metrics Server 0.8.x requires Kubernetes >=1.31. Select a stable supported
   Kubernetes version compatible with your reviewed addons. Do not use an old
   class slide's Kubernetes version without review.
2. For a new local lab, a policy-capable Minikube example is:

   ```bash
   minikube start --driver=docker --cni=calico
   minikube addons enable ingress
   kubectl get nodes
   kubectl get pods -n kube-system
   kubectl get storageclass
   ```

   Existing clusters must be checked for policy enforcement; merely creating
   NetworkPolicy resources does not enforce them. Do not reinstall a CNI over an
   existing cluster. The default dynamic StorageClass must provision RWO volumes
   and support fsGroup ownership for the PostgreSQL PVC. Otherwise configure a
   reviewed storage-class patch. Never delete an existing PVC to fix permissions.
3. Configure the release image before deployment. Get the digest of a successful
   CI runtime image from GHCR; do not invent a digest or rely on a locally loaded
   `physio-api:tf` image. API and migration must use the same image, including the
   new application schema-readiness checks and POSTGRES_* URL handling.

   ```bash
   (cd deploy/local && kubectl kustomize . >/dev/null)
   # Using the standalone kustomize CLI (install its reviewed pinned release):
   # cd deploy/local
   # kustomize edit set image ghcr.io/abdallah-altawab/depi_devops_project=ghcr.io/abdallah-altawab/depi_devops_project@sha256:ACTUAL_DIGEST
   ```

   Replace ACTUAL_DIGEST; keep the change in Git so other team members deploy
   the same release. `RELEASE_REQUIRED` intentionally fails closed until set.
   A private GHCR package needs a pull Secret in physio and imagePullSecrets on
   API/migration Pods; do not commit registry tokens. Public package access must
   be confirmed from a machine without your login.
4. Create the namespace and application Secret outside Git. `envFrom` passes
   POSTGRES_* fields; the application uses SQLAlchemy URL.create, not raw URL
   interpolation, so reserved characters in passwords are supported.

   ```bash
   kubectl apply -f k8s/namespace.yaml
   read -r -s -p 'Database password: ' POSTGRES_PASSWORD; echo
   secretfile=$(mktemp)
   chmod 600 "$secretfile"
   printf '%s' "$POSTGRES_PASSWORD" > "$secretfile"
   kubectl create secret generic physio-secret -n physio \
     --from-file=POSTGRES_PASSWORD="$secretfile" --dry-run=client -o yaml | kubectl apply -f -
   rm -f "$secretfile"
   unset POSTGRES_PASSWORD
   ```

   Do not print/capture the Secret or include it in evidence. Changing this
   Secret does not rotate the password inside an already initialized Postgres
   volume; use an explicit DB rotation procedure.
5. Install Metrics Server once (do not also enable Minikube's competing addon):

   ```bash
   kubectl apply -k k8s/bootstrap/metrics-server
   kubectl rollout status deployment/metrics-server -n kube-system --timeout=180s
   kubectl wait apiservice/v1beta1.metrics.k8s.io --for=condition=Available --timeout=180s
   kubectl top nodes
   ```

   This downloads the pinned upstream manifest and needs internet access.
   Kubelet authentication/authorization and trusted serving certificates must
   work. Diagnose certificate errors rather than globally using
   `--kubelet-insecure-tls`. Any disposable-lab exception must be documented and
   must not enter the shared/default configuration. Prometheus does not replace
   Metrics Server for this CPU-based HPA.
6. Render before applying, and server-dry-run against the test cluster:

   ```bash
   kubectl kustomize deploy/local >/tmp/physio-rendered.yaml
   kubectl apply --dry-run=server -f /tmp/physio-rendered.yaml
   ```

   Change ingress class/host per environment. DNS/hosts entry, Minikube networking
   and optional TLS are workstation-specific prerequisites, not hidden files to
   copy from another teammate. Do not expose the patient API publicly without
   application authentication/authorization and HTTPS.

## Deployment sequence

ArgoCD path (recommended): merge the reviewed release/configuration to main,
install ArgoCD using a reviewed chart version, then register its Application.
Waves: namespace -4; configuration/accounts/RBAC/policies -3; DB/PVC/Service -2;
migration Sync hook -1; API 0; HPA/Ingress 1. Job has a DB wait init container,
a 300-second deadline, bounded retries, and BeforeHookCreation. A new full sync
recreates the migration hook; no migration runs independently in each API Pod.
Do not selective-sync API or bypass the hook. Keep failed Job logs for diagnosis.

Non-Argo bootstrap path (only before Argo owns the application): apply namespace,
configuration, accounts, RBAC, policies and PostgreSQL first. Wait explicitly:

```bash
kubectl apply -f k8s/configmap.yaml -f k8s/serviceaccounts.yaml -f k8s/rbac.yaml -f k8s/network-policies.yaml -f k8s/postgres.yaml
kubectl rollout status deployment/postgres -n physio --timeout=300s
```

Render the chosen overlay so its exact image applies to Job and API. Apply only
its migration Job first; wait for Complete, stop on Failed/nonzero/timeout and
inspect logs. Only then apply API, HPA, and optional Ingress. An existing completed
Job must be recreated for a new release, only after confirming no migration is
running. `kubectl apply -k` all at once does NOT implement Argo waves.

Readiness also checks the Alembic revision. Fresh-schema/migration failure must
leave new API Pods unready and without Service endpoints. Liveness tests process
health, not DB connectivity. A startup probe allows initial API startup time.
Existing replicas may serve while a later migration runs: require compatible
expand/contract migrations, or drain/maintenance mode if all traffic must stop.
Rolling back an image is not automatically rolling back the DB schema.

## Security and verification

API/migration run as UID 10001 with read-only root, writable /tmp, no privilege
escalation, dropped capabilities, RuntimeDefault seccomp and token automount off.
Postgres Debian image runs as UID/GID 999 with fsGroup 999 and writable data,
/run and /tmp mounts. Review UID and volume compatibility if changing its image.
Do not enable namespace-wide restricted admission until every workload passes it.

Application accounts have no Kubernetes API grants. physio-observer is a scoped
read-only Role; an administrator explicitly binds a real reviewed team identity.
It grants no Secret access, exec, mutation, or cluster-wide rights. Verify:

```bash
kubectl auth can-i get secrets --as=system:serviceaccount:physio:physio-api -n physio
kubectl auth can-i create pods --as=system:serviceaccount:physio:physio-migrate -n physio
```

Both should be `no`. Running impersonation checks requires operator permission.

NetworkPolicies default-deny both directions, then allow DNS to kube-system
kube-dns, API/migration to DB:5432, nginx controller and monitoring Prometheus to
API:8000. Match actual DNS/controller/Prometheus pod and namespace labels; do not
weaken selectors to all namespaces to work around misconfiguration. Prometheus
shares the HTTP port, so this is not URL-path filtering. Connection tests must
prove BOTH allowed and denied traffic on your CNI:

- API can execute a DB query; migration completes; readiness is 200.
- Ingress requests reach API; Prometheus scrapes /metrics if installed.
- A disposable unlabelled client Pod cannot connect to postgres:5432/API:8000.
- A client with the deliberate API label in physio can reach postgres:5432.
  Labels are trusted identities only if users cannot create/relabel Pods; RBAC
  is part of the boundary. Remove test Pods afterwards.

Never grant app identities Kubernetes read access just to poll Job state.
NodePort bypass is removed; port-forward is an operator debugging path, not a
NetworkPolicy test. Host/node traffic behavior is CNI-dependent.

## HPA acceptance test

Before load: `kubectl top pods -n physio`, `kubectl get hpa -n physio`, and
`kubectl describe hpa physio-api -n physio` must show usable CPU metrics, not
<unknown>, and healthy ScalingActive/AbleToScale conditions. API requests are
100m CPU; target utilization is 70%, min 2/max 5. API Deployment intentionally
omits replicas; Argo ignores /spec/replicas with RespectIgnoreDifferences=true.

Use a bounded, authorized load generator against the configured Ingress on an
isolated test cluster. Root/health endpoints may not consume enough CPU to
trigger scaling; use representative requests and do not alter metrics to fake
success. Watch `kubectl get hpa -n physio -w` and record request rate,
latency/errors, CPU, desired/current/ready replica counts and HPA events. Stop
load; allow at least the 300-second downscale stabilization window plus controller
sampling before judging convergence to 2. Five replicas still share the same
local machine capacity. Scale-up is not capacity expansion of the laptop.

## Failure tests and evidence

On a disposable fresh DB: delay DB startup; migration must wait. Force a migration
failure in a test-only image; Argo must report failure and not roll out new API.
Verify readiness returns 503 for wrong/missing schema. Test healthy fresh install,
re-sync/no image change, new image migration, and failed upgrade with old replicas.
Capture no credentials. Record timestamp, commit, versions, exact commands, exit
codes, screenshots/logs and actual outcomes for every scenario.

Current validation status:
- Both local and monitoring Kustomize overlays render successfully.
- The isolated depi-test cluster is Ready with Calico workloads running.
- Ingress controller rollout succeeded.
- Metrics Server v0.8.0 rollout succeeded, its APIService is Available,
  and kubectl top nodes returns CPU and memory usage.
- Kubelet TLS verification remains enabled. This Minikube lab required
  hostname resolution and an explicitly trusted public kubelet certificate
  bundle obtained through Minikube SSH and verified with OpenSSL.
- The hostname/IP mapping and trust ConfigMap are cluster-specific runtime
  configuration, not portable defaults; regenerate and verify them for a
  different or recreated cluster.
- Application deployment and migration completed on a new PVC.
- HPA scale-up/down, scoped RBAC, and database NetworkPolicy allow/deny
  tests passed. See the runtime evidence below.
- Clean-teammate-clone validation remains pending.


## User-operated Kubernetes runtime evidence (2026-12-11)

Environment: Ubuntu 24.04 WSL2, Minikube context `depi-test`, Calico,
Kubernetes v1.37.0. Repository configuration: merge commit `69048e4`.
Published application image source revision:
`99cf0906dd6477ad3b7266d20c60e334db3e0b99`.

API and migration image:
`ghcr.io/abdallah-altawab/depi_devops_project@sha256:c70fd2b2a910ce2d6edcd406fbb50732398e2cc404b72bfc12803f7e5d79af8b`

### Deployment and scaling

- PostgreSQL ran on a newly provisioned Bound PVC.
- Initial migration Job completed; API liveness and database/schema readiness
  returned success.
- Ingress routing succeeded using Host `physio.local` through a localhost
  port-forward to the ingress controller.
- Metrics Server APIService became Available with kubelet TLS verification
  enabled and an explicitly verified lab-specific public certificate bundle.
- Bounded read-only load completed 35,459 successful requests with zero
  observed request errors in 180.1 seconds (approximately 196.9 requests/sec).
- HPA events recorded scale-up from 2 to 5 replicas above the CPU target,
  then scale-down to 2 after load stopped and stabilization elapsed.
- These observations are not a latency benchmark or a production capacity claim.

### Security checks

- Application ServiceAccounts were denied listing Pods, reading Secrets,
  and creating Deployments.
- A temporary observer binding allowed Pod reads in physio and denied
  Pod deletion, Secret reads, and Pod reads in kube-system.
  The temporary binding was removed.
- A disposable unlabelled Pod resolved PostgreSQL DNS but its TCP connection
  to PostgreSQL timed out. The same Pod connected successfully after receiving
  the permitted migration-client label. The Pod was then deleted.
- The TCP test did not authenticate to PostgreSQL and did not test denied API
  access. Pod-label identity depends on restricting Pod creation/relabeling.
- One API Pod passed runtime checks for non-root execution, read-only root
  filesystem, NoNewPrivs, zero effective capabilities, and no mounted
  ServiceAccount token.

### Isolated migration failure and recovery

- Tests used namespace `physio-migration-test`, a separate database Secret,
  and a new PVC; no production-like application credentials were copied.
- Alembic targeted the nonexistent revision
  `depi_intentional_missing_revision` and exited with code 255.
- The manual gate detected Job failure and did not deploy the test API.
- A separate recovery Job ran the original `alembic upgrade head`,
  completed with exit code 0, and only then did the manual gate deploy
  the test API. Its rollout and readiness check passed.
- The original physio application remained Ready at the recorded checkpoints.
  Continuous availability throughout the experiment was not measured.
- This verifies the manual lab gate, not native Kubernetes dependency ordering
  or ArgoCD sync behavior. The failure occurred during revision resolution,
  not midway through a SQL migration.

### Remaining acceptance

- Coordinate ArgoCD full-sync failure/ordering verification with the Phase 6 owner.
- Validate delayed database startup and failed upgrades with existing replicas.
- Metrics Server trust preparation is documented and tested on the existing cluster; verify it on a teammate machine.
- Run the clean-clone procedure on a teammate machine.
- Rehearse backup/restore before using real data.

## Single-node Minikube kubelet TLS trust

Use this lab-only procedure when Metrics Server reports kubelet certificate
validation errors and the kubelet uses a separate self-signed CA.
Do not apply it to production or multi-node clusters. Prefer properly issued
and rotated kubelet serving certificates outside this disposable lab.

Requirements: Bash, Python 3, OpenSSL, kubectl and Minikube. Metrics Server
v0.8.0 must already be installed from this repository. No Python packages
are required for the commands below.

Choose the existing Minikube profile and matching kubectl context explicitly.
Do not copy another teammate's certificate, IP address or kubeconfig.

Run the following block from the repository root. It reads only the public
kubelet certificate bundle through authenticated Minikube SSH, verifies its
hostname and trust chain, and prepares a local patch. It does not read keys.

```bash
(
set -eu
umask 077

PROFILE="depi-test"
CONTEXT="depi-test"
WORK="$(mktemp -d "$HOME/physio-metrics-trust.XXXXXX")"

kubectl --context="$CONTEXT" get nodes -o json > "$WORK/nodes.json"
minikube -p "$PROFILE" ip > "$WORK/profile-ip.txt"

python3 - "$WORK" <<'PY'
import ipaddress
import json
import sys
from pathlib import Path

work = Path(sys.argv[1])
nodes = json.loads((work / "nodes.json").read_text())["items"]
assert len(nodes) == 1, "Only single-node Minikube is supported"
addresses = {
    item["type"]: item["address"]
    for item in nodes[0]["status"]["addresses"]
}
hostname = addresses["Hostname"]
ip = addresses["InternalIP"]
assert hostname and all(c.isalnum() or c in ".-" for c in hostname)
ipaddress.ip_address(ip)
assert ip == (work / "profile-ip.txt").read_text().strip(), (
    "Profile/context mismatch; stop without patching"
)
(work / "hostname.txt").write_text(hostname)
(work / "ip.txt").write_text(ip)
PY

HOSTNAME="$(cat "$WORK/hostname.txt")"
NODE_IP="$(cat "$WORK/ip.txt")"

minikube -p "$PROFILE" ssh -- \
  "sudo cat /var/lib/kubelet/pki/kubelet.crt" \
  > "$WORK/kubelet-public.crt"

openssl verify \
  -CAfile "$WORK/kubelet-public.crt" \
  -verify_hostname "$HOSTNAME" \
  "$WORK/kubelet-public.crt"

kubectl --context="$CONTEXT" -n kube-system create configmap \
  physio-lab-kubelet-trust \
  --from-file=ca.crt="$WORK/kubelet-public.crt" \
  --dry-run=client -o yaml > "$WORK/trust-configmap.yaml"

python3 - "$HOSTNAME" "$NODE_IP" "$WORK" <<'PY'
import json
import sys
from pathlib import Path

hostname, ip, directory = sys.argv[1:]
patch = {
    "spec": {"template": {"spec": {
        "hostAliases": [{"ip": ip, "hostnames": [hostname]}],
        "volumes": [{
            "name": "kubelet-trust",
            "configMap": {"name": "physio-lab-kubelet-trust"},
        }],
        "containers": [{
            "name": "metrics-server",
            "args": [
                "--cert-dir=/tmp",
                "--secure-port=10250",
                "--kubelet-preferred-address-types=Hostname,InternalIP,ExternalIP",
                "--kubelet-use-node-status-port",
                "--metric-resolution=15s",
                "--kubelet-certificate-authority=/etc/kubelet-trust/ca.crt",
            ],
            "volumeMounts": [{
                "name": "kubelet-trust",
                "mountPath": "/etc/kubelet-trust",
                "readOnly": True,
            }],
        }],
    }}}
}
Path(directory, "patch.json").write_text(json.dumps(patch, indent=2))
PY

printf 'Prepared files in: %s\n' "$WORK"
printf 'Context=%s Hostname=%s IP=%s\n' "$CONTEXT" "$HOSTNAME" "$NODE_IP"
)
```

Stop on any failure. Review the generated files and selected context before
applying. Set WORK to the printed directory in your current terminal.
The patch replaces the Metrics Server argument list and hostAliases; review
any existing customizations before using it.

```bash
# Replace the example path with the directory printed above:
WORK="/home/YOUR_USER/physio-metrics-trust.ACTUAL_SUFFIX"
CONTEXT="depi-test"

kubectl --context="$CONTEXT" -n kube-system apply \
  -f "$WORK/trust-configmap.yaml"

kubectl --context="$CONTEXT" -n kube-system patch deployment metrics-server \
  --type=strategic --patch-file="$WORK/patch.json"

kubectl --context="$CONTEXT" -n kube-system rollout status \
  deployment/metrics-server --timeout=180s

kubectl --context="$CONTEXT" wait apiservice/v1beta1.metrics.k8s.io \
  --for=condition=Available --timeout=180s

kubectl --context="$CONTEXT" top nodes
```

Never use --kubelet-insecure-tls as the shared default. Do not commit generated
cluster certificates or patches. Reinspect and regenerate the trust material
after cluster recreation, certificate rotation or node address changes.
Reapplying the upstream Metrics Server manifest can overwrite these runtime
customizations; recheck the Deployment after upgrades.

The documented parameterized procedure was executed successfully on the
existing depi-test cluster on 2026-12-11: public certificate verification passed,
Metrics Server rollout completed, the metrics APIService became Available,
kubectl top nodes returned metrics, and HPA reported CPU utilization.
A clean teammate-machine test remains pending; this does not establish
compatibility with every Minikube configuration.
