"""Dependency-free deployment contract checks; runtime checks live in the runbook."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class KubernetesContracts(unittest.TestCase):
    def read(self, name):
        return (ROOT / name).read_text(encoding="utf-8")

    def test_base_has_no_optional_crds_or_ingress(self):
        base = self.read("k8s/kustomization.yaml")
        for name in ("service-monitor.yaml", "prometheus-rules.yaml", "ingress.yaml"):
            self.assertNotIn(name, base)
        self.assertIn("hpa.yaml", base)

    def test_application_is_not_tied_to_local_images_or_nodeport(self):
        api = self.read("k8s/api.yaml")
        self.assertNotIn("physio-api:tf", api)
        self.assertIn("type: ClusterIP", api)
        self.assertNotIn("replicas:", api)
        self.assertIn("startupProbe:", api)

    def test_migration_is_a_blocking_sync_hook(self):
        job = self.read("k8s/migrate-job.yaml")
        for value in ('argocd.argoproj.io/hook: Sync',
                      'argocd.argoproj.io/sync-wave: "-1"',
                      'argocd.argoproj.io/hook-delete-policy: BeforeHookCreation',
                      'activeDeadlineSeconds: 300', 'wait-for-db'):
            self.assertIn(value, job)
        self.assertNotIn("PreSync", job)

    def test_security_and_accounts_apply_to_every_workload(self):
        for name in ("api.yaml", "postgres.yaml", "migrate-job.yaml"):
            text = self.read("k8s/" + name)
            for setting in ("runAsNonRoot: true", "allowPrivilegeEscalation: false",
                            "type: RuntimeDefault", "drop: [ALL]",
                            "automountServiceAccountToken: false"):
                self.assertIn(setting, text, name)

    def test_hpa_is_bounded_and_has_stabilization(self):
        text = self.read("k8s/hpa.yaml")
        for setting in ("autoscaling/v2", "minReplicas: 2", "maxReplicas: 5",
                        "averageUtilization: 70", "stabilizationWindowSeconds: 300"):
            self.assertIn(setting, text)

    def test_network_policy_and_scoped_rbac(self):
        policy = self.read("k8s/network-policies.yaml")
        for setting in ("default-deny", "policyTypes: [Ingress, Egress]",
                        "kube-system", "monitoring", "ingress-nginx", "5432"):
            self.assertIn(setting, policy)
        rbac = self.read("k8s/rbac.yaml")
        self.assertNotIn("ClusterRole", rbac)
        self.assertNotIn('verbs: ["*"]', rbac)
        self.assertNotIn("RoleBinding", rbac)  # Bind explicitly to a reviewed human identity.

    def test_argo_tracks_main_and_respects_hpa(self):
        app = self.read("argocd/application.yaml")
        self.assertIn("targetRevision: main", app)
        self.assertIn("/spec/replicas", app)
        self.assertIn("RespectIgnoreDifferences=true", app)


if __name__ == "__main__":
    unittest.main()
