#!/usr/bin/env bash
# Every Terraform check that needs no AWS account and costs nothing: format, validity, tests
# against a pretend AWS, and a scan for unsafe settings. Needs only Docker.
set -euo pipefail
cd "$(dirname "$0")/.."

TERRAFORM=hashicorp/terraform@sha256:6d6999dfef9c3b8c2e2b34bd13cd8c5f856b17565933d505c62add4893891a0f # 1.17.3
TFLINT=ghcr.io/terraform-linters/tflint@sha256:65b9944a9274c4989492c1d79998c2801664bf8a55fddb4bd3a9e6d73a006ddc # 0.66.0
TRIVY=ghcr.io/aquasecurity/trivy@sha256:bcc376de8d77cfe086a917230e818dc9f8528e3c852f7b1aff648949b6258d1c # 0.69.3

tf() { local dir=$1; shift; docker run --rm -e TF_IN_AUTOMATION=1 -v "$PWD/terraform:/tf" -w "/tf/$dir" "$TERRAFORM" "$@"; }

echo "== format"
tf . fmt -recursive -check -diff

echo "== nothing is open to the whole internet"
# Trivy 0.69 does not report a database port open to everyone (tried), so look for it here.
if grep -rnE '0\.0\.0\.0/0|::/0' terraform --include='*.tf' --include='*.tfvars' --exclude-dir=.terraform; then exit 1; fi

check_part() {
  # readonly: fail when a provider is not the one recorded in .terraform.lock.hcl
  tf "$1" init -backend=false -input=false -lockfile=readonly -no-color >/dev/null &&
    tf "$1" validate -no-color &&
    tf "$1" test -no-color
}
scan() {
  # The modules' own example folders are never used.
  docker run --rm -v "$PWD/terraform:/tf:ro" -v "$PWD/.trivyignore.yaml:/ignore.yaml:ro" "$TRIVY" config --quiet \
    --ignorefile /ignore.yaml --severity MEDIUM,HIGH,CRITICAL --skip-dirs '**/examples' "$@" /tf
}

LOGS=$(mktemp -d)
trap 'rm -rf "$LOGS"' EXIT
failed=0
# Shows each part's output in one piece and remembers a failure.
finish() { if wait "$2"; then echo "== $1: ok"; else echo "== $1: FAILED"; failed=1; fi; cat "$LOGS/$1"; }

check_part bootstrap > "$LOGS/bootstrap" 2>&1 & bootstrap=$!
check_part platform > "$LOGS/platform" 2>&1 & platform=$!
finish bootstrap "$bootstrap"
finish platform "$platform"
[[ $failed = 0 ]] || exit 1

# After the parts above: these two also read the modules they downloaded.
docker run --rm -v "$PWD/terraform:/tf:ro" -w /tf "$TFLINT" --recursive > "$LOGS/tflint" 2>&1 & lint=$!
scan --exit-code 1 > "$LOGS/trivy" 2>&1 & trivy=$!
finish tflint "$lint"
finish trivy "$trivy"
[[ $failed = 0 ]] || exit 1

# Trivy also "passes" when it read nothing.
seen=$(scan --format json)
for file in bootstrap/main.tf platform/database.tf; do
  grep -q "\"Target\": \"$file\"" <<< "$seen" || { echo "Trivy did not read $file"; exit 1; }
done
echo "All Terraform checks passed"
