#!/usr/bin/env bash
# Proves, on the local cluster, that nobody notices a release, a lost pod or a lost machine.
# Traffic runs the whole time; every request must succeed and every save must be in the database.
set -euo pipefail
cd "$(dirname "$0")/.."
CTX=kind-hisaab
NS=hisaab-local
k() { kubectl --context "$CTX" -n "$NS" "$@"; }
D=deployment/hisaab-bolo
IMAGE=$(k get "$D" -o jsonpath='{.spec.template.spec.containers[0].image}')
NODE=
cleanup() {
  [[ -z "$NODE" ]] || kubectl --context "$CTX" uncordon "$NODE" >/dev/null
  k delete pod load --ignore-not-found --now >/dev/null 2>&1 || true
}
trap cleanup EXIT
ready() { k rollout status "$D" --timeout=120s >/dev/null; }

FAILED=0
# during <what> <command...>: runs the command while traffic flows, then reads the result
during() {
  local what=$1 out; shift
  k delete pod load --ignore-not-found --now >/dev/null 2>&1
  sed "s|IMAGE|$IMAGE|" dev/load.yaml | k apply -f - >/dev/null
  k wait --for=condition=Ready pod/load --timeout=60s >/dev/null
  sleep 2
  "$@" >/dev/null 2>&1; ready; sleep 2
  k exec load -- kill 1 # "stop": the pod prints its result and ends
  k wait --for=jsonpath='{.status.containerStatuses[0].state.terminated}' pod/load --timeout=40s >/dev/null
  out=$(k logs load | grep RESULT || echo "no result")
  if [[ $out == *'"failed":{}'* ]] && [[ $(sed -E 's/.*"saved":([0-9]+),"inDatabase":([0-9]+).*/\1=\2/' <<<"$out") =~ ^([0-9]+)=([0-9]+)$ ]] && [[ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[2]}" ]]
  then echo "PASS  $what  ${out#RESULT }"; else echo "FAIL  $what  ${out#RESULT }"; FAILED=1; fi
}

NODES=$(k get pods -l app.kubernetes.io/name=hisaab-bolo -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sort -u | wc -l | tr -d ' ')
echo "copies run on $NODES machines"

lose_pod() { k delete "$(k get pods -l app.kubernetes.io/name=hisaab-bolo -o name | head -1)"; }
lose_machine() {
  # not the database's machine: there is only one local database
  local db; db=$(k get pod postgres-0 -o jsonpath='{.spec.nodeName}')
  NODE=$(kubectl --context "$CTX" get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | grep -vx "$db" | head -1)
  kubectl --context "$CTX" drain "$NODE" --ignore-daemonsets --delete-emptydir-data --pod-selector='app!=load' --timeout=90s
}
during "new release" k rollout restart "$D"
during "one pod deleted" lose_pod
during "one machine drained" lose_machine
exit $FAILED
