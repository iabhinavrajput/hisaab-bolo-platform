#!/usr/bin/env bash
# Every check that needs no cluster. The same script runs on a computer and in GitHub Actions,
# so a pull request never fails for a reason you cannot see at home. Needs only Docker.
set -euo pipefail
cd "$(dirname "$0")/.."

# Locked by digest: a tag can be moved to other code, a digest cannot.
HELM=alpine/helm@sha256:7a67b35df96f2ebc295072d4748a82853224c8ea70eed5aaddc107482d0589ba # 4.3.3
KUBECONFORM=ghcr.io/yannh/kubeconform@sha256:85dbef6b4b312b99133decc9c6fc9495e9fc5f92293d4ff3b7e1b30f5611823c # 0.7.0
TRIVY=ghcr.io/aquasecurity/trivy@sha256:bcc376de8d77cfe086a917230e818dc9f8528e3c852f7b1aff648949b6258d1c # 0.69.3
SHELLCHECK=koalaman/shellcheck@sha256:61862eba1fcf09a484ebcc6feea46f1782532571a34ed51fedf90dd25f925a8d # 0.11.0
KUBE=1.35.0 # the cluster's version

in_docker() { docker run --rm -v "$PWD:/repo:ro" -w /repo "$@"; }
render() { in_docker "$HELM" template hisaab-bolo charts/hisaab-bolo --kube-version "$KUBE" "$@"; }
# The second place has the schemas of ArgoCD's own kinds.
CRDS=https://raw.githubusercontent.com/datreeio/CRDs-catalog/949aa8790a8382b195262b7b0655f7c91989fb62
conform() {
  docker run --rm -i "$KUBECONFORM" -strict -summary -kubernetes-version "$KUBE" -schema-location default \
    -schema-location "$CRDS/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json" -
}

echo "== shell scripts"
in_docker "$SHELLCHECK" --severity=warning scripts/*.sh

echo "== chart"
in_docker "$HELM" lint charts/hisaab-bolo --strict --set image.tag=lint

echo "== the chart refuses a missing or moving image tag"
for tag in "" latest; do
  if render --set "image.tag=$tag" >/dev/null 2>&1; then echo "accepted the tag '$tag'"; exit 1; fi
done

# What the chart makes, written out, so that both checks below see the real result.
OUT=$(mktemp -d "$PWD/.lint.XXXXXX") # inside the repo: Docker on a Mac may not see /tmp
trap 'rm -rf "$OUT"' EXIT
for env in envs/*.yaml; do
  # local.yaml gets its tag from dev-up.sh; every other environment must name its own
  set -- -f "$env"
  [[ $env != envs/local.yaml ]] || set -- "$@" --set image.tag=lint
  render "$@" > "$OUT/env-$(basename "$env")"
done
render --set image.tag=lint,autoscaling.enabled=true,ingress.enabled=true,ingress.host=example.com,ingress.tlsSecret=tls,ai.existingSecret=ai > "$OUT/everything-on.yaml"
for file in dev/*.yaml; do sed "s|: IMAGE$|: hisaab-bolo:lint|" "$file" > "$OUT/local-$(basename "$file")"; done

echo "== Kubernetes accepts it"
for file in "$OUT"/*.yaml; do
  basename "$file"
  conform < "$file" # not inside echo "$(...)": that would hide a failure
done

for file in argocd/*.yaml; do
  echo "$file"
  conform < "$file"
done

echo "== unsafe settings"
trivy() { docker run --rm -v "$OUT:/scan:ro" -v "$PWD/.trivyignore.yaml:/ignore.yaml:ro" "$TRIVY" config --quiet --ignorefile /ignore.yaml --severity MEDIUM,HIGH,CRITICAL "$@" /scan; }
trivy --exit-code 1
# Trivy also "passes" when it could not read a file, so count what it really looked at.
want=$(find "$OUT" -name '*.yaml' | wc -l | tr -d ' ')
got=$(trivy --format json | grep -c '"Class": "config"' || true)
if [[ $got != "$want" ]]; then echo "Trivy read $got of $want files"; exit 1; fi
echo "Trivy read all $got files"
echo "All checks passed"
