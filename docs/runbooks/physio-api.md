# Physio API runbook

Commands assume the current Kubernetes context is the project's local Minikube
cluster.

For the current release procedure use `docs/kubernetes-deployment.md`. Do not
assume that reverting an image also reverts the schema: exact-head readiness
will reject an older image after a newer migration. Never run a blind Alembic
downgrade. Confirm revision compatibility and use the reviewed backup/recovery
plan for an incompatible change. HPA may legitimately maintain more than two
replicas; two is the configured minimum, not a fixed desired count.

## API target unavailable

1. Check pods and events: `kubectl get pods -n physio` and
   `kubectl get events -n physio --sort-by=.lastTimestamp`.
2. Check the Service endpoints: `kubectl get svc,endpoints -n physio`.
3. Check API logs: `kubectl logs -n physio deployment/physio-api --all-containers=true --tail=100`.
4. Check that Prometheus selects the `physio-api` ServiceMonitor and can scrape
   `/metrics`.
5. If a recent image or manifest change caused the failure, revert that Git
   change and let ArgoCD reconcile it. Do not delete the PostgreSQL PVC.

## Fewer than two API replicas are ready

Inspect `kubectl describe pods -n physio -l app=physio-api` and recent events.
Fix the reported cause (image pull, failed probe, resource pressure, or config)
and confirm the deployment has two available replicas.

## 5xx rate or p95 latency is high

Check recent application logs and database readiness. Compare the alert start
time with the latest Git revision and CI run. Recover by reverting a faulty
application/configuration change; adjust thresholds only after reviewing a
representative baseline.

## PostgreSQL is unavailable

Check `kubectl get pods,pvc -n physio` and PostgreSQL logs. The project uses a
single PostgreSQL pod and PVC; a pod restart is not backup or disaster recovery.
Preserve the PVC and escalate before any action that could replace or remove it.

## Compose backup and restore rehearsal

Use synthetic data only. With the intended Compose project running and at least
one synthetic appointment in its database, run the PowerShell rehearsal from
the repository root:

```powershell
.\scripts\validate-compose-backup-restore.ps1 -ProjectName physio-monitoring
```

The script creates a custom-format `pg_dump`, restores it to a uniquely named
temporary database in the same PostgreSQL container, compares appointment row
counts, then drops only that temporary database and removes its temporary dump.
It refuses to overwrite an existing dump and does not modify the source
database. The backup file temporarily contains the source database; keep the
Compose database synthetic and do not share the dump. A successful run verifies
row-count recovery only; it is not a production backup schedule or a full
disaster-recovery exercise.

## After recovery

Confirm API readiness, two ready replicas, Prometheus target UP, and alert
resolved. Record the incident, Git revision, cause, and recovery steps.
