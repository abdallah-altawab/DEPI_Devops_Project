# ArgoCD deployment

Canonical instructions: [Kubernetes deployment](../docs/kubernetes-deployment.md).
The Application tracks `main` and `deploy/local`. Merge these changes and
configure an actual GHCR image digest before registering it. Do not sync the
`RELEASE_REQUIRED` placeholder. The application requires a bootstrapped cluster,
its external Secret, functional storage, CNI policy enforcement, and Metrics Server.
Use the monitoring overlay only after installing the Prometheus Operator CRDs.

Database, migration, and API use Sync waves. A failed migration blocks new API
rollout. Do not selective-sync the API: Argo hooks are not run during selective
sync. Existing old replicas can keep serving during upgrades; use compatible
expand/contract migrations or a scheduled maintenance procedure.


## Synchronization policy

The Application manifest enables automated sync, pruning, and self-healing.
Argo CD watches `main` at `deploy/local`; after a Git change is available and
the Application is OutOfSync, it attempts synchronization without a normal
`kubectl apply` step. `selfHeal: true` also re-syncs drifted live resources,
while `prune: true` allows resources removed from the desired manifests to be
deleted. `CreateNamespace=true` and `RespectIgnoreDifferences=true` remain
enabled, and the HPA-owned `physio-api` replica field remains ignored.

Manual sync is still useful for a controlled operation or inspection, but it is
not required for normal GitOps releases. Do not sync `RELEASE_REQUIRED` or
register the Application until a real GHCR digest has been promoted. Automated
sync, self-heal, and prune have been configured locally but have not been
tested against a live cluster.

Prune is deliberately broad for this single Application: it manages the
`physio` namespace resources rendered by `deploy/local`, including the API,
migration hook, PostgreSQL Deployment and PVC, ConfigMap, ServiceAccounts,
RBAC, NetworkPolicies, HPA, and Ingress. Removing a manifest from Git can
delete its live counterpart; review PVC, Secret, database, and namespace
changes separately before merging. No `allowEmpty` or destructive force sync
option is enabled.

Exact-head schema readiness can make old-version replicas unready after a
schema revision changes. Zero-downtime upgrades are not yet demonstrated.

## Phase 3 acceptance procedures

These procedures are preparation only. Run them later against a disposable or
explicitly approved cluster after checking context, credentials, storage,
CNI policy enforcement, Metrics Server, the external `physio-secret`, an
Ingress controller, and a real immutable GHCR digest.

Inspect status and evidence with:

```bash
argocd app get physio -n argocd
argocd app history physio -n argocd
kubectl -n argocd get application physio -o yaml
kubectl -n argocd get events --sort-by=.lastTimestamp
kubectl -n argocd logs deploy/argocd-application-controller --since=15m
```

For automated sync, record a baseline `argocd app get` result, merge a
harmless Git-managed change such as a ConfigMap annotation, and capture the
Application transition from OutOfSync to Synced/Healthy without manually
applying the resource. For self-heal, after the baseline is Synced, add a
temporary annotation directly to `physio-config` in the cluster, observe
OutOfSync, and verify Argo CD removes the annotation. Revert any test change
and capture before/after Application and resource output.

For prune, do not add a disposable object to `deploy/local`: that overlay is
the production Application source. Instead, create a temporary Argo CD
Application in a disposable namespace pointing at a separately reviewed test
overlay containing one harmless ConfigMap. Add the ConfigMap, sync it, remove
only that test manifest from the overlay, and verify that only the test object
is pruned. Delete the temporary Application and namespace only after recording
the result. If an isolated test Application cannot be approved, defer prune
testing rather than testing deletion against `physio` resources.

## Rollback procedures

GitOps rollback is preferred. Identify the bad deployment commit, create a new
revert commit through the normal PR process, render and validate
`deploy/local`, merge the revert into `main`, and let Argo CD synchronize the
reverted desired state. This keeps Git, Argo CD history, and the deployed
digest aligned.

An operational Argo CD rollback is temporary and does not rewrite Git. Argo CD
does not allow rollback while automated sync is enabled. For an approved
incident procedure, first disable automated sync in the Application (for
example, `argocd app set physio -n argocd --sync-policy none`), record the
current Git revision and Application history, perform the rollback to a known
good history entry, and monitor health. Re-enable automated sync only after
the Git desired state has been reconciled; otherwise Git will remain newer and
automated sync can immediately restore the Git revision. Never describe an
Argo CD rollback alone as a permanent release change.

For rollback acceptance, prepare two known-good immutable digest commits,
promote the newer one through the normal PR process, and later execute either
the Git revert path or the controlled Argo CD operational path. Capture the
commit SHA, image digest, Application history, sync result, resource health,
and API readiness evidence for both revisions. No rollback has been executed
locally or against a cluster.

## CI image updates

The repository workflow builds the runtime target and publishes the public
image `ghcr.io/abdallah-altawab/depi_devops_project` with both `latest` and a
full commit-SHA tag. Kubernetes does not deploy `latest`: the GitOps update
changes the `digest` in `deploy/local/kustomization.yaml`, and that overlay
applies the same `@sha256:<64-hex>` reference to the API Deployment and
migration Job. The SHA tag remains available for traceability.

The Argo CD Application follows `main` at `deploy/local`; it does not follow
the base `k8s/` directory directly. A successful `main` build updates the
fixed `automation/update-image` branch, then creates or updates its PR as a
draft using a GitHub App installation token. The PR is kept as a draft while
the job waits for the explicitly dispatched validation and the native
`pull_request` checks named `Schema and deployment regression tests` and
`Build, Test and Security Scan`. The job verifies the PR number, branch, exact
head SHA, check-run association, and `main` freshness before marking the PR
ready. It never merges the PR. The PR must be merged into `main` before Argo
CD can observe the digest. The Application now enables automated sync,
pruning, and self-healing; live acceptance testing remains a separate,
unperformed step.
Native `pull_request` checks are attached by GitHub to the synthetic merge ref;
the polling therefore requires both that ref and the check run's association
with the exact PR head SHA.

The update job requires repository secrets `GH_APP_ID` and
`GH_APP_PRIVATE_KEY`. Install the App only in this repository with Contents:
read and Pull requests: write permissions. Missing credentials fail the job
closed before PR creation; there is no fallback to a `GITHUB_TOKEN`-created
PR. The update job's `GITHUB_TOKEN` additionally has Checks: read permission
for native check-run polling; the App token is not used for Checks API polling.
The dispatched validation uses the repository `GITHUB_TOKEN` only to start the
validation-only workflow, and publishing/promotion remain restricted to a push
on `main`. Failures, cancellation, missing checks, stale heads, API errors, or
timeout leave the PR as a draft and fail the update job.
The dispatched run is an additional workflow gate; it is not itself a
PR-required status check. Only the native `pull_request` check runs can satisfy
the required-check rules configured in GitHub.

All referenced GitHub Actions are pinned to immutable commit SHAs. The Trivy
scanner container is pinned separately to
`aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36`.
Merge queue support is not implemented; configure a `merge_group` validation
trigger before enabling a GitHub merge queue. Live App authentication,
workflow, GHCR, and Argo CD testing remains pending.

### Validation correlation and stale-PR limits

Before dispatching validation, the update job records the current UTC epoch,
the exact `automation/update-image` commit SHA, and a randomly generated
correlation token. The token is passed as the `dispatch_token` input and is
included in the run name. Polling accepts only a newly observed run whose
workflow name, `workflow_dispatch` event, run title, creation time, and
`headSha` all match those recorded values. Run discovery and completion
polling are bounded; API errors, missing runs, unexpected states, failures,
cancellation, and timeouts fail the update job closed.

The fixed update branch is serialized with workflow concurrency, and the job
rejects unrelated branch changes and a source commit that is no longer the
current `main`. These checks cannot close the final race in which `main`
advances after the last check but before a human merges the PR. Protect `main`
in GitHub and enable **Require pull requests**, require the two named checks,
enable **Require branches to be up to date before merging**, block force pushes
and deletion, and restrict bypass permissions. A merge queue is optional
additional protection. No branch-protection, ruleset, or merge-queue setting is
changed by this repository workflow.
