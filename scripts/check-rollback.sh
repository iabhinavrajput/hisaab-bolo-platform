#!/usr/bin/env bash
# Proves that a bad release takes itself back. In its own namespace, deleted at the end:
# the good version runs, a broken one (3 of 10 reads fail) is released under live traffic, and
# then a good release must go through. Needs scripts/argocd-up.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
CTX=kind-hisaab
NS=hisaab-rollback
k() { kubectl --context "$CTX" -n "$NS" "$@"; }
cleanup() { kubectl --context "$CTX" delete namespace "$NS" --ignore-not-found --wait=false >/dev/null; }
trap cleanup EXIT
fail() { echo "FAIL  $1"; k get rollout,analysisrun,pods 2>/dev/null || true; exit 1; }

value() { sed -n "s/^  $1: //p" envs/staging.yaml; }
REPO=ghcr.io/iabhinavrajput/hisaab-bolo
GOOD=$REPO:$(value tag)@$(value digest)
release() { helm upgrade --install hisaab-bolo charts/hisaab-bolo --kube-context "$CTX" -n "$NS" -f envs/staging.yaml "$@" >/dev/null; }
image() { k get rollout hisaab-bolo -o jsonpath='{.spec.template.spec.containers[0].image}'; }
phase() { k get rollout hisaab-bolo -o jsonpath='{.status.phase} {.status.observedGeneration} {.metadata.generation}'; }
# until <phase> <seconds>: waits for the newest change to reach that phase
until_phase() {
  local p seen now
  for _ in $(seq "$2"); do
    read -r p seen now <<<"$(phase)"
    [[ $p = "$1" && $seen = "$now" ]] && return 0
    sleep 1
  done
  return 1
}
traffic() { sed "s|IMAGE|$GOOD|" dev/load.yaml | k apply -f - >/dev/null; k wait --for=condition=Ready pod/load --timeout=60s >/dev/null; }
# Stops the traffic and puts what the users saw in OUT.
result() {
  k exec load -- kill 1 # "stop": the pod prints its result and ends
  k wait --for=jsonpath='{.status.containerStatuses[0].state.terminated}' pod/load --timeout=40s >/dev/null
  OUT=$(k logs load | sed -n 's/^RESULT //p')
  [[ -n $OUT ]] || { k logs load; fail "the traffic gave no result"; }
  k delete pod load >/dev/null
}

echo "Building a broken version"
# Copied out and in again as one layer: kind cannot load an image that shares its layers with a
# download that Docker keeps only in part.
docker rm -f hisaab-broken >/dev/null 2>&1 || true
docker run --name hisaab-broken --entrypoint sh "$GOOD" -c "sed -i \"s|app.get('/api/state', (req, res) => |&Math.random() < 0.3 ? res.status(500).json({ error: 'broken' }) : |\" server/index.js && grep -q \"error: 'broken'\" server/index.js"
docker export hisaab-broken | docker import --change 'USER node' --change 'WORKDIR /app' --change 'ENV NODE_ENV=production PORT=3000 DATA_DIR=/app/data' --change 'CMD ["node","server/index.js"]' - "$REPO:broken" >/dev/null
docker rm hisaab-broken >/dev/null
kind load docker-image "$REPO:broken" --name hisaab 2>/dev/null

kubectl --context "$CTX" delete namespace "$NS" --ignore-not-found --timeout=90s >/dev/null # left from an earlier run
kubectl --context "$CTX" create namespace "$NS" >/dev/null
kubectl --context "$CTX" label namespace "$NS" pod-security.kubernetes.io/enforce=restricted >/dev/null
PASS=$(openssl rand -hex 24)
k create secret generic hisaab-bolo-db --from-file=POSTGRES_PASSWORD=<(printf %s "$PASS") --from-file=DATABASE_URL=<(printf 'postgres://hisaab:%s@postgres:5432/hisaab' "$PASS") >/dev/null
k apply -f dev/postgres.yaml >/dev/null
k rollout status statefulset/postgres --timeout=120s >/dev/null
release
until_phase Healthy 90 || fail "the good version did not start"
echo "The good version runs"

traffic; sleep 2; T=$SECONDS
release --set image.tag=broken,image.digest=
[[ $(image) = *:broken ]] || fail "the broken version was not released"
until_phase Degraded 120 || fail "the broken version was not stopped"
T=$((SECONDS - T)); sleep 3
[[ $(k get pods -l app.kubernetes.io/name=hisaab-bolo -o jsonpath='{range .items[*]}{.spec.containers[0].image}{"\n"}{end}' | grep -vc ':broken$') -ge 2 ]] || fail "the old copies are gone"
echo "PASS  broken release taken back by itself after ${T}s"
result
echo "      users meanwhile: $OUT"
echo "      the test said:   $(k logs -l app.kubernetes.io/component=canary-test --tail=1)"

release # what reverting the commit in Git does
until_phase Healthy 60 || fail "going back to the good version"
traffic; sleep 2; T=$SECONDS
release --set env.RELEASE=next # a good new version
until_phase Healthy 120 || fail "a good release did not go through"
T=$((SECONDS - T))
result
[[ $OUT = *'"failed":{}'* ]] || fail "users saw errors in a good release: $OUT"
echo "PASS  good release went through in ${T}s"
echo "      users meanwhile: $OUT"
