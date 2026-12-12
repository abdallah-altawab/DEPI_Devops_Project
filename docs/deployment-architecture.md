# Team deployment architecture and acceptance evidence

## Ownership and supported paths

1. **Terraform/Docker:** a single-host application stack for teammates with a Linux Docker engine. Terraform owns its network, volume, image, DB, one-shot migration and API. This is not a Kubernetes provisioner or AWS deployment.
2. **Kubernetes/GitOps:** the same application release runs on a pre-existing cluster. ArgoCD owns application resources; the cluster administrator owns the CNI, ingress controller, storage provisioner, Metrics Server and optional monitoring CRDs. Terraform/Docker does not own these Kubernetes objects.

A clone is not sufficient without documented prerequisites: Docker/cluster access, provider downloads, a pullable release image, a private local Secret, a functioning StorageClass, and a NetworkPolicy-capable CNI. On Minikube choose a policy-capable CNI during cluster creation (for example Calico); do not replace an existing cluster's CNI casually. Ubuntu/WSL2 is the team command environment; macOS/Linux equivalents require the same Docker/cluster capabilities. Native Windows shell provisioning is not assumed.

Kubernetes image configuration must use one **published GHCR digest** for API and migration; no mutable `latest` and no machine-local `physio-api:tf`. The release-selection step is intentionally mandatory. Publishing the modified source through CI is necessary before the new application readiness gate exists in the deployed image. Private GHCR packages require a pull Secret; tokens never belong in Git.

## Startup contract

DB healthy -> migration finishes successfully -> new API rollout -> readiness -> Service endpoints.

Argo full sync uses waves and a Sync hook; a PreSync hook cannot depend on a database created later during Sync. Direct `kubectl apply -k` does not implement Argo ordering. Follow the explicit manual sequence in the Kubernetes guide instead. Do not use selective sync for releases with migrations.

Readiness compares the database Alembic heads with the heads bundled in the application image. Empty or outdated schemas fail closed with HTTP 503; liveness remains independent. Readiness is routing protection for Services, not authorization for direct Pod access. Do not expose Pods directly.

The current exact-head readiness gate makes old-version replicas unready after a schema revision changes, even for compatible changes. Brief unavailability is therefore possible; zero-downtime is not claimed. During upgrades existing processes can remain live: migrations must use an expand/contract, backward-compatible strategy. Destructive or incompatible migrations require an explicit maintenance window, backup/restore rehearsal and removal of old API traffic first. Never run the migration concurrently in every API replica. A successful Job is necessary, not evidence of a zero-downtime or reversible database migration.

## Security and scaling boundaries

API/migration use the image's non-root UID, least privileges, RuntimeDefault seccomp and a read-only root with writable temporary storage. PostgreSQL needs its own identity and writable PVC; validate ownership on a **new disposable volume** first. Never recursively chown or delete an existing teammate's data to make a test pass.

Workload ServiceAccounts have no Kubernetes API privileges or mounted tokens. A namespaced read-only operator Role is separate from application identities. Kubernetes RBAC does not authenticate API users. The demo API has no application authentication: keep access local/internal and use synthetic patient data only.

NetworkPolicies require an enforcing CNI. Their existence alone proves nothing: test allowed API/migration-to-DB traffic and denied unrelated-Pod traffic. DNS, ingress-controller and Prometheus access are deliberate exceptions; adjust selectors for the actual cluster labels. With NodeLocal DNS or host-network ingress, validate the path before deployment.

CPU-based HPA requires Metrics Server and resource requests, not Prometheus. HPA owns replicas, not Argo's fixed replica count. HPA is not node autoscaling; a small machine may have Pending replicas. PostgreSQL is single-instance, not HA. PVC survival is not a backup.

## Verification performed in this editing session (2026-12-10)

- Schema tests were written first and failed on the missing implementation (RED).
- Python 3.12 isolated venv: 18 API/schema/readiness/settings tests passed against a **new disposable SQLite database**, including real Alembic upgrade and the empty-schema HTTP 503 check.
- `pytest ... --cov=app --cov-fail-under=80`: application statement coverage **96.09%**. This is not PostgreSQL, Docker or cluster coverage. Dependency deprecation warnings remain.
- Docker executable is present but the Docker engine named pipe is unavailable. No Docker apply, real PostgreSQL integration, live Kubernetes deployment, HPA scale-up/down or NetworkPolicy enforcement test is claimed.
- Terraform-specific executed commands and exact results are recorded separately in `terraform-validation.md`.

## Required team acceptance before calling the release verified

Use a fresh clone and isolated DB/namespace; record commit, image digest, tool versions, context and timestamps. Never attach plan/state/Secrets or raw environment variables to public evidence.

| Check | Pass condition | Runtime status |
|---|---|---|
| PostgreSQL startup delayed | Migration waits within bounded timeout | Pending |
| Migration intentionally fails on disposable deployment | New API not published/ready; logs explain failure | Terraform/Docker verified; Kubernetes manual gate failure/recovery verified; ArgoCD pending |
| Blank database | Alembic upgrades; API create/read/update/delete smoke tests pass | Compose test service passed 28 tests on 2026-12-12; live create/PUT/delete smoke passed in isolated Compose project, with PUT fields verified |
| Unchanged infrastructure | Post-apply plan is `No changes` | User verified exit 0 on successful and recovered Docker stacks |
| Fresh teammate clone | Documented setup succeeds without personal paths/local images | Pending |
| Metrics/HPA under bounded load | Metrics available; replicas rise and fall after stabilization | Passed: 2 -> 5 -> 2 replicas |
| RBAC | Read-only operator allowed reads, denied mutation and Secrets | Passed with impersonation; temporary binding removed |
| NetworkPolicy | Approved paths succeed; unrelated Pod cannot reach DB | Passed for database TCP allow/deny and DNS; unauthorized API access not tested |
| Persistence/recovery | Backup restored on disposable storage and data verified | Passed 2026-12-12 in isolated Compose project: 1 synthetic appointment restored and row count matched |

No cloud billing account is required for these local-team tests. Do not represent this as a deployed AWS platform or a guaranteed error-free production system.

The appointment `PUT /api/v1/appointments/{id}` endpoint replaces the editable
appointment fields and returns 404 for an unknown ID. Its implementation and
regression tests are present in the current working tree. The Compose test
service passed 28 tests on 2026-12-12, including update, not-found and invalid
payload cases. A live isolated Compose smoke check also passed: readiness was
ready, a synthetic appointment was created and updated through PUT, updated
fields were verified in the response, and the record was deleted afterward.

The Compose backup/restore rehearsal is documented in
`docs/runbooks/physio-api.md` and implemented by
`scripts/validate-compose-backup-restore.ps1`. It passed on 2026-12-12 against
the isolated `physio-backup-check` Compose project. A custom-format backup of
one synthetic appointment was restored to a disposable database; the restored
appointment row count matched. The rehearsal removed its temporary database
and dump. This verifies row-count recovery only, not a production backup
schedule or full disaster recovery.

Later user-operated WSL2 results supersede initial assistant-side Docker
availability limits for the Docker path only. See `terraform-validation.md` for
the evidence, build-context workaround, observed failure gate and recovery.

## Local Docker Compose validation (2026-12-12)

The user confirmed successful execution on Windows with Docker Desktop at
repository commit `80cc412`. Commands confirmed successful, in execution order:

```powershell
docker version
docker compose version
docker compose config --quiet
docker compose build api migrate tests
docker compose run --rm tests
docker compose up --build
```

The Compose configuration check, image builds, test service command, and stack
startup all completed successfully. No test count, individual test output, or
endpoint/health-check response was provided, so none is asserted here.

The detached worktree at this commit was subsequently revalidated on
2026-12-12. The API image built and started using temporary Compose overrides
for an isolated image tag and localhost port; liveness returned `alive`, and
readiness returned `ready` with the database connected. Tracked worktree files
matched `80cc412`; a pre-existing untracked local Compose override was left
untouched. This validates the recorded commit, not the newer uncommitted
working-tree changes.

## Later Kubernetes validation (2026-12-11)

The earlier editing-session Docker availability statement is historical.
Subsequent user-operated WSL2 Docker results are documented in
`terraform-validation.md`; Kubernetes runtime results are documented in
`kubernetes-deployment.md`, under "User-operated Kubernetes runtime evidence".

Kubernetes manual migration failure/recovery, HPA scale-up/down, scoped RBAC,
database TCP NetworkPolicy enforcement, and sampled API runtime security checks
were verified. ArgoCD sync behavior and teammate clean-clone validation remain
unverified. These results do not establish production readiness or AWS deployment.
