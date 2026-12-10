# Terraform Docker deployment: validation and operational evidence

## Scope and ownership

This is an optional single-host Docker path, not a Kubernetes provisioner. The
Kubernetes/ArgoCD path is separate; never let both tools manage the same resources.
Use Linux containers with a reachable Docker daemon, Terraform >=1.7,<2 and the
locked kreuzwerker/docker 3.9.0 provider. A clone location containing spaces is
supported: the build context is an absolute provider argument, not shell text.
The provider build uses the classic Docker builder; Docker Desktop configurations
using the containerd image store may require switching to the classic image store
(see the provider's docker_image build caveat). Do not silently change teammates'
Docker configuration. Docker CLI context selection is not necessarily inherited by
the provider: use its documented DOCKER_HOST/TLS configuration when non-default.

## Startup contract

1. Terraform creates the database and waits up to 120 seconds for its healthcheck.
2. A one-shot migration uses exactly the API image ID, with a 300-second process
   deadline. attach waits for process exit; must_run=false alone is NOT a gate.
3. A resource lifecycle postcondition requires exit_code=0. A nonzero exit prevents
   dependent API creation. API healthcheck readiness is awaited for 120 seconds.
4. Image source hashes include paths/content and exclude Python bytecode caches.
   A changed image ID replaces migration/API; DB replacement reruns migration.
   A no-op plan should remain a no-op after a successful deployment.

POSTGRES_* is passed separately and app.db_settings constructs the SQLAlchemy URL,
so passwords containing @, %, / or : are not interpolated into a URL or shell.
PostgreSQL names are restricted to identifiers for the healthcheck command.
The API is bound to loopback by default; this portable teammate environment is
not authorization to expose patient data publicly.

A failed postcondition does not necessarily taint an existing migration container.
After diagnosing and correcting the failure, review a recovery plan using:

```bash
terraform plan -replace=module.physio_stack.docker_container.migrate
```

Do not blindly apply or delete the database volume. Changing a password env var
on an initialized PostgreSQL volume does NOT change the existing database role's
password; rotate it in PostgreSQL deliberately. Migrations must be backward
compatible: existing old API containers may continue serving during an update.
These gates do not create a global maintenance window for breaking migrations.
Back up and test restore before schema changes. Never destroy production data.

## Repeatable validation (Ubuntu/WSL terminal)

From the repository root, enter infra/terraform/docker. Keep Terraform state,
plans, variable values and TF_LOG output out of Git: they can contain passwords.
Do not paste secrets in shell command arguments, screenshots or team chats.

```bash
cd infra/terraform/docker
umask 077
read -rsp 'Database password (16+ chars): ' TF_VAR_postgres_password; echo
export TF_VAR_postgres_password
terraform init -lockfile=readonly
terraform fmt -recursive
terraform fmt -check -recursive
terraform validate
terraform test
terraform plan -input=false
unset TF_VAR_postgres_password
```

The committed mock-provider tests exercise startup configuration, migration
failure and input rejection without contacting Docker. They do not prove real
container startup, image build compatibility or migration success. An actual
plan can contact Docker and the registry but does not apply changes.

## Initial assistant-side environment checks (2026-12-10)

- Existing base commit: c2d6202 (working tree changes under review).
- Terraform CLI lookup: unavailable on this Windows execution environment.
- Download/install attempt: sandbox network blocked; escalation was interrupted.
- `terraform fmt -check -recursive infra/terraform/docker`: attempted by root;
  shell exit 1: terraform not recognized (Terraform itself did not execute).
- `terraform -chdir=infra/terraform/docker validate`: attempted by root;
  shell exit 1: terraform not recognized.
- terraform test: NOT EXECUTED, blocked by missing CLI/provider init.
- `terraform -chdir=infra/terraform/docker plan -input=false`: attempted by root;
  shell exit 1: terraform not recognized. Docker daemon also unavailable.
- No terraform apply/destroy or real Docker resource creation was performed.

The following checks were initially pending and are superseded where explicitly
verified in the user-operated acceptance results below. Remaining checks require
a teammate to run commands with Docker running,
record Terraform/Docker versions, OS, commit, exit codes and sanitized summaries.
Then test a fresh deployment, slow DB startup, intentional failing migration,
successful recovery, special-character password and no-change re-plan. Record
API readiness and migration exit status. Do not claim these runtime tests passed
until their evidence exists. Local state is not a shared remote backend; use one
operator and protect/backup the state outside Git.

Provider semantics reviewed against the pinned source:
https://github.com/kreuzwerker/terraform-provider-docker/blob/v3.9.0/docs/resources/container.md
https://github.com/kreuzwerker/terraform-provider-docker/blob/v3.9.0/internal/provider/resource_docker_container_funcs.go
https://github.com/kreuzwerker/terraform-provider-docker/blob/v3.9.0/docs/resources/image.md

## User-operated WSL2 acceptance results

Evidence source: user-pasted Ubuntu terminal output in the project chat, plus
the user's explicit confirmation of recovery and the final no-change plan.
These commands were run by the user, not by the assistant. Base commit was
`c2d6202` with uncommitted fixes; no new release commit or GHCR digest is claimed.

Environment: Ubuntu 24.04.4 LTS on WSL2 x86_64; Terraform 1.17.2;
Docker Engine 29.6.2 through Docker Desktop; 4 CPUs and approximately 8 GiB RAM.

| Check | Observed result |
|---|---|
| Formatting, initialization, validation | User ran fmt; init and validate succeeded |
| Mock regression tests | 3 passed, 0 failed |
| Isolated successful deployment | `physio-check-*`, port 8001, separate new DB volume |
| Startup sequence | DB healthy; migration exited 0 before API creation; API healthy |
| HTTP checks | Liveness alive; readiness ready/database connected |
| Live PostgreSQL API checks | Create 201, get/list 200, invalid input 422, delete 204, subsequent get/delete 404 |
| API Update | Not implemented; not tested or claimed as full CRUD |
| Stable successful deployment | `No changes`, detailed plan exit code 0 |
| Deliberate migration failure | Independent lab/state and `physio-fail-*` resources on port 8002; RuntimeError marker; exit code 1 |
| Failure gate | Resource postcondition failed; API container was not created; original port 8001 remained ready |
| Recovery | Test-only migration changed to no-op; image/migration replaced, API created; DB/volume/network preserved |
| Recovery verification | User confirmed migration exit 0, both APIs ready, `No changes` and exit code 0 |

### Build context workaround and reproducibility limits

Build from the Windows-mounted checkout failed (legacy compressed-context error;
direct BuildKit attempt then reported xattr permission denied on `.pytest_cache`).
Building a clean context on the WSL Linux filesystem succeeded. Root variable
`build_context` selects this directory, while the original Terraform state stays
in its existing root. `resource_prefix` selects isolated names. These are runtime
inputs, not personal absolute paths to commit as defaults.

Copy only Dockerfile, .dockerignore, requirements.txt, alembic.ini, app and alembic;
exclude bytecode. Refresh that copy whenever source changes: a stale copy deploys
stale code. This workaround is not yet a clean-clone automation contract. Prefer
a reviewed Linux-home checkout/workflow for teammates and verify it separately.
Do not move or duplicate a live state to change build context. Re-plan after
changing inputs; never reuse a partially applied or superseded saved plan.

The original stopped `physio-*` resources were not deleted or adopted. Failure
test migration `depi_failure_probe` exists only in the disposable lab, not in the
application release. Do not publish that test context. Keep lab state/plan files
private. The two states refer to the same postgres image tag; do not blindly
destroy either stack/image without reviewing shared-image ownership.

Still pending: controlled slow-DB test, physical PostgreSQL password edge-case
test, backup/restore, fresh teammate clone, and all live Kubernetes/HPA/security
acceptance checks. Terraform failure/recovery evidence does not certify them.
