#!/usr/bin/env bash
# Brings the local cluster back after a restart of the computer or of Docker, and waits until
# everything on it works again. Nothing is rebuilt and no data is lost. Safe to run at any time.
set -euo pipefail
CTX=kind-hisaab # always named, so another cluster is never touched by mistake
k() { kubectl --context "$CTX" --request-timeout=10s "$@"; }

if ! docker info >/dev/null 2>&1; then
  if ! command -v colima >/dev/null; then echo "Start Docker first" >&2; exit 1; fi
  colima start
fi
NODES=$(docker ps -a --filter label=io.x-k8s.kind.cluster=hisaab --format '{{.Names}}')
[[ -n $NODES ]] || { echo "There is no cluster yet: scripts/dev-up.sh makes it" >&2; exit 1; }
xargs docker start <<<"$NODES" >/dev/null

# Three machines share one Linux, and its limit of 128 file watchers is too low for them: kube-proxy
# then stops with "too many open files", and pods on that machine reach nothing. Linux forgets the
# new limit at every restart. The first machine can set it for all.
docker exec hisaab-control-plane sysctl -qw fs.inotify.max_user_instances=512

echo "Waiting for the cluster..."
for ((i = 0; i < 60; i++)); do
  k get --raw /readyz >/dev/null 2>&1 && break
  sleep 2
done
k wait --for=condition=Ready node --all --timeout=8s >/dev/null 2>&1 || kubectl --context "$CTX" wait --for=condition=Ready node --all --timeout=120s >/dev/null

# Pods that are not ready, without the finished ones.
waiting() { k get pods -A --no-headers | awk '{ split($3, n, "/"); if (n[1] != n[2] && $4 != "Completed") print $1, $2, $4 }'; }
# What failed before the limit was raised is tried again only after a growing pause of up to
# five minutes. A new pod starts at once; its Deployment or DaemonSet makes it.
sleep 20
waiting | awk '$3 ~ /CrashLoopBackOff|Error|Unknown/ { print $1, $2 }' | while read -r ns pod; do
  k -n "$ns" delete pod "$pod" --wait=false
done
for ((i = 0; i < 60; i++)); do
  LEFT=$(waiting) && [[ -z $LEFT ]] && { echo "Everything runs again"; exit 0; }
  sleep 3
done
echo "Still not ready:" >&2
echo "$LEFT" >&2
exit 1
