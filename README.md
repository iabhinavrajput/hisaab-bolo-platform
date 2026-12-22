# hisaab-bolo-platform

GitOps platform that runs [hisaab-bolo](https://github.com/iabhinavrajput/hisaab-bolo), a Node.js and PostgreSQL app, on Kubernetes. It starts on a local kind cluster and then moves to Amazon EKS.

**Status: work in progress.** The checklist below shows what works today.

## Planned architecture

```mermaid
flowchart LR
  CI[hisaab-bolo CI<br/>test, scan, sign] --> R[GHCR<br/>signed image]
  G[This repo<br/>Helm values per environment] --> A[ArgoCD]
  R --> K
  A --> K[Kubernetes<br/>dev, staging, production]
  T[Terraform<br/>VPC, EKS, RDS, IAM] --> K
```

## Progress

- [x] Signed amd64 and arm64 images, built by the [app's pipeline](https://github.com/iabhinavrajput/hisaab-bolo/blob/main/docs/ci-pipeline.md)
- [x] App runs correctly with more than one replica
- [x] Helm chart
- [x] ArgoCD on kind, with dev, staging and production
- [ ] Canary releases with automatic rollback
- [ ] Terraform for VPC, EKS, RDS and IAM, with a plan on every pull request
- [ ] One full run on EKS, then `terraform destroy`

## Run it on your computer

Needs Docker, [kind](https://kind.sigs.k8s.io), kubectl, Helm 4, and the [app repo](https://github.com/iabhinavrajput/hisaab-bolo) next to this one.

```bash
scripts/dev-up.sh     # cluster, database, image, app
scripts/check.sh      # a release, a lost pod and a lost machine, under live traffic
scripts/dev-down.sh   # delete the cluster and its data
```

`scripts/lint.sh` runs the checks that need no cluster, and only Docker: ShellCheck, `helm lint`, kubeconform (is every file valid for this Kubernetes version?) and Trivy (is any setting unsafe?). GitHub Actions runs the same script on every pull request. It also counts the files Trivy read, because Trivy reports success when it could not read any.

## Dev, staging and production with ArgoCD

```bash
scripts/argocd-up.sh   # ArgoCD and the three environments, on the same local cluster
```

Git decides what runs. Each environment is one small file: `envs/dev.yaml`, `envs/staging.yaml`, `envs/production.yaml`.

**To release a version:** put the image's tag and digest in `envs/dev.yaml` through a pull request. When it works there, do the same for staging, then production. **To go back:** revert that commit.

| Environment | A change in Git | A change made by hand |
|---|---|---|
| dev, staging | Applied without asking | Undone within seconds |
| production | Waits until a person presses Sync | Shown as "OutOfSync", not touched |

- All three run the same image, named by digest, so what was tried in staging is exactly what reaches production.
- The ArgoCD project may use only this repo and these three namespaces, and may not create Secrets.
- The namespaces, passwords and local databases are made by the script. On AWS, Terraform and RDS take over that part.

## The Helm chart

`charts/hisaab-bolo` runs the app against an external PostgreSQL.

| Choice | Why |
|---|---|
| No default image tag; `latest` is refused | What runs is always one known build. A digest can be added to lock it completely. |
| Passwords only by Secret name | Nothing secret is in Git or in the Helm values. |
| New pod ready before an old one stops, plus a 5-second drain | Kubernetes needs a moment to stop sending traffic to a pod; without the wait, some requests hit a closed server. |
| Liveness does not ask the database, readiness does | A database problem stops traffic but never restarts healthy pods in a loop. |
| Copies spread over machines, with a disruption budget | Losing or upgrading one machine leaves a copy running. |
| Non-root, read-only disk, no capabilities, no Kubernetes token | Passes the `restricted` pod security level, which the dev namespace enforces. |
| Memory and disk limits, but no CPU limit | One copy cannot fill the machine. A CPU limit would slow the app even when the machine is idle. |

## What was measured

On the local cluster, with two copies and steady traffic (each request saves or reads real data):

| Event | Failed requests | Saves lost |
|---|---|---|
| New release | 0 of 712 | 0 |
| One pod deleted | 0 of 360 | 0 |
| One machine drained | 0 of 792 | 0 |
| New release **without** the 5-second drain | 4 of 714 | 0 |

- A release with an image that does not exist is undone by Helm; the two old copies keep serving.
- With the database off for 45 seconds, the pods leave the Service but are not restarted. They were ready again 6 seconds after it was switched back on.

## Tools

Kubernetes, kind, Helm, ArgoCD, Argo Rollouts, Terraform, AWS
