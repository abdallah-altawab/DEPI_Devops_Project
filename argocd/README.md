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


## Release bootstrap status

Automated sync, pruning and self-healing are temporarily disabled in the
Application manifest. Publish the reviewed runtime image, pin its GHCR digest,
and verify the deployment before explicitly enabling and testing automation.
Do not sync RELEASE_REQUIRED.

Exact-head schema readiness can make old-version replicas unready after a
schema revision changes. Zero-downtime upgrades are not yet demonstrated.
