#!/usr/bin/env bash
# Installs ArgoCD and Argo Rollouts on the local cluster and hands it the three environments. Safe to run again.
#   REVISION=<branch> scripts/argocd-up.sh   follow a branch instead of main (to try a change)
set -euo pipefail
cd "$(dirname "$0")/.."
CTX=kind-hisaab # always named, so another cluster is never touched by mistake
REVISION=${REVISION:-main}
k() { kubectl --context "$CTX" "$@"; }

kind get clusters 2>/dev/null | grep -qx hisaab || kind create cluster --config kind/cluster.yaml --wait 120s

k create namespace argocd --dry-run=client -o yaml | k apply -f -
k apply --server-side --force-conflicts -k argocd/install >/dev/null
k -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
for d in applicationset-controller redis repo-server server; do
  k -n argocd rollout status "deployment/argocd-$d" --timeout=300s
done

k create namespace argo-rollouts --dry-run=client -o yaml | k apply -f -
k apply --server-side --force-conflicts -k argocd/rollouts >/dev/null
k -n argo-rollouts rollout status deployment/argo-rollouts --timeout=300s

# What ArgoCD does not manage: the namespace, its password, and a local database instead of RDS.
for ns in dev staging production; do
  k create namespace "$ns" --dry-run=client -o yaml | k apply -f -
  k label namespace "$ns" pod-security.kubernetes.io/enforce=restricted --overwrite
  if ! k -n "$ns" get secret hisaab-bolo-db >/dev/null 2>&1; then
    PASS=$(openssl rand -hex 24) # made here, kept only in the cluster
    k -n "$ns" create secret generic hisaab-bolo-db --from-file=POSTGRES_PASSWORD=<(printf %s "$PASS") \
      --from-file=DATABASE_URL=<(printf 'postgres://hisaab:%s@postgres:5432/hisaab' "$PASS")
  fi
  k -n "$ns" apply -f dev/postgres.yaml
done

k apply -f argocd/project.yaml
sed "s|targetRevision: main|targetRevision: $REVISION|" argocd/environments.yaml | k apply -f -
cat <<TEXT

ArgoCD follows the branch "$REVISION". To look at it:
  kubectl --context $CTX -n argocd port-forward service/argocd-server 8443:443
  open https://localhost:8443   (user: admin; the browser warns about a self-made certificate)
  password: kubectl --context $CTX -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
TEXT
