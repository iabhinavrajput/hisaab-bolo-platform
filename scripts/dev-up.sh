#!/usr/bin/env bash
# Creates the local cluster and runs the app on it. Safe to run again.
#   scripts/dev-up.sh [path to the hisaab-bolo repo]
set -euo pipefail
cd "$(dirname "$0")/.."
APP=${1:-../hisaab-bolo}
CTX=kind-hisaab # always named, so another cluster is never touched by mistake
NS=hisaab-local
k() { kubectl --context "$CTX" -n "$NS" "$@"; }

kind get clusters 2>/dev/null | grep -qx hisaab || kind create cluster --config kind/cluster.yaml --wait 120s

TAG=dev-$(git -C "$APP" rev-parse --short=12 HEAD)
[[ -z "$(git -C "$APP" status --porcelain)" ]] || TAG=$TAG-$(date +%s) # uncommitted changes: a new name each time
docker build -t "hisaab-bolo:$TAG" "$APP"
kind load docker-image "hisaab-bolo:$TAG" --name hisaab

kubectl --context "$CTX" create namespace "$NS" --dry-run=client -o yaml | kubectl --context "$CTX" apply -f -
# The strictest built-in rules: no root, no extra rights.
kubectl --context "$CTX" label namespace "$NS" pod-security.kubernetes.io/enforce=restricted --overwrite
if ! k get secret hisaab-bolo-db >/dev/null 2>&1; then
  PASS=$(openssl rand -hex 24) # made here, kept only in the cluster
  k create secret generic hisaab-bolo-db --from-file=POSTGRES_PASSWORD=<(printf %s "$PASS") \
    --from-file=DATABASE_URL=<(printf 'postgres://hisaab:%s@postgres:5432/hisaab' "$PASS")
fi
k apply -f dev/postgres.yaml
k rollout status statefulset/postgres --timeout=180s
helm upgrade --install hisaab-bolo charts/hisaab-bolo --kube-context "$CTX" -n "$NS" \
  -f envs/local.yaml --set image.tag="$TAG" --rollback-on-failure --timeout 4m
k get pods -o wide
echo "Open it:  kubectl --context $CTX -n $NS port-forward service/hisaab-bolo 8080:80   then http://localhost:8080"
