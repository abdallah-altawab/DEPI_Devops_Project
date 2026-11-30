# ArgoCD (Phase 6)

`application.yaml` defines the `physio` application. ArgoCD watches
`feature/phase6-argocd-salah` in this repository, builds the resources under
`k8s/`, and deploys them to the `physio` namespace with automated sync,
pruning, and self-healing enabled.

Install ArgoCD in Minikube and register the application with:

```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update
kubectl create namespace argocd
helm install argocd argo/argo-cd --namespace argocd
kubectl apply -f argocd/application.yaml
```

The API image must be loaded into Minikube, and the database password is
intentionally not stored in Git. Create `physio-secret` in `physio` before the
application syncs, then check `kubectl get applications -n argocd` and
`kubectl get all -n physio`.
