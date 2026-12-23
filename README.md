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
- [x] Canary releases with automatic rollback
- [x] Terraform for VPC, EKS, RDS and IAM, tested without an AWS account
- [ ] Terraform plan on every pull request (needs the AWS account)
- [ ] One full run on EKS, then `terraform destroy`

## Run it on your computer

Needs Docker, [kind](https://kind.sigs.k8s.io), kubectl, Helm 4, and the [app repo](https://github.com/iabhinavrajput/hisaab-bolo) next to this one.

```bash
scripts/dev-up.sh     # cluster, database, image, app
scripts/check.sh      # a release, a lost pod and a lost machine, under live traffic
scripts/check-rollback.sh   # a broken release takes itself back (after argocd-up.sh)
scripts/start.sh      # bring the cluster back after a restart of the computer or of Docker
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

## Releases that take themselves back

In all three environments [Argo Rollouts](https://argoproj.github.io/rollouts/) releases a new version in steps:

1. One pod of the new version joins the old ones and gets a share of the traffic (about a third with two copies).
2. A test sends it 400 requests: the page, the health check, a read, and a save that must be refused. It never stores anything, so it is safe in production.
3. More than one failure: the new pod is removed and the old version stays. Otherwise the new version replaces the old one.

`scripts/check-rollback.sh` tries it under live traffic, with a version in which 3 of 10 reads fail:

| Release | Result | What users saw |
|---|---|---|
| Broken version | Taken back by itself in 21 s | 40 of 1,930 requests failed (2%), no save lost |
| Good version | Live in 23 s | 0 of 1,876 failed |

After a rollback Git still names the broken version and ArgoCD shows "Degraded": revert the commit. The test sends its own requests; judging by real users' errors needs metrics, which is the next project, [monitoring](https://github.com/iabhinavrajput/hisaab-bolo-monitoring).

If pods or `kubectl logs -f` say "too many open files", the Docker machine needs a higher limit; see [kind's known issues](https://kind.sigs.k8s.io/docs/user/known-issues/#pod-errors-due-to-too-many-open-files).

## The Helm chart

`charts/hisaab-bolo` runs the app against an external PostgreSQL.

| Choice | Why |
|---|---|
| No default image tag; `latest` is refused | What runs is always one known build. A digest can be added to lock it completely. |
| Passwords only by Secret name | Nothing secret is in Git or in the Helm values. |
| New pod ready before an old one stops, plus a 5-second drain | Kubernetes needs a moment to stop sending traffic to a pod; without the wait, some requests hit a closed server. |
| Liveness does not ask the database, readiness does | A database problem stops traffic but never restarts healthy pods in a loop. |
| Metrics on a separate port, not in the Service | Prometheus reads every pod; visitors cannot. The setup is in [hisaab-bolo-monitoring](https://github.com/iabhinavrajput/hisaab-bolo-monitoring). |
| Copies spread over machines, with a disruption budget | Losing or upgrading one machine leaves a copy running. |
| Non-root, read-only disk, no capabilities, no Kubernetes token | Passes the `restricted` pod security level, which the dev namespace enforces. |
| Memory and disk limits, but no CPU limit | One copy cannot fill the machine. A CPU limit would slow the app even when the machine is idle. |

## AWS with Terraform

**Not applied to a real AWS account yet.** The code is checked against a pretend AWS, which proves our own choices, not that AWS accepts every value.

| Folder | What it makes |
|---|---|
| `terraform/bootstrap` | Once per account: a bucket for Terraform's state (versioned, encrypted, private, every access recorded) and e-mails at 20, 50 and 100% of a monthly budget |
| `terraform/platform` | Network in two zones, EKS with two ARM nodes, PostgreSQL 17, and a role that can read only the database password |

| Choice | Why |
|---|---|
| No default for who may reach the Kubernetes API | You must name your own address. Anything larger than a /24 is refused. |
| Database without a route to the internet, open only to the nodes | The rule is one complete list, and a test fails if anything is added to it. |
| AWS makes the database password | It is never in Git or in Terraform's state. |
| `temporary = true` by default | Cheap and easy to delete. `false` adds a standby database, 14 days of backups, deletion protection and a second way out. |

`scripts/lint-terraform.sh` runs format, validation, 10 tests, tflint and Trivy in Docker, here and on every pull request. Trivy did not report a database port opened to everyone when we tried it, so the script and a test check that themselves.

To run it, with AWS credentials set up:

```bash
cd terraform/bootstrap && terraform init && terraform apply -var alert_email=<your e-mail>
cd ../platform && terraform init -backend-config=bucket=<state_bucket from above>
terraform apply -var 'admin_cidrs=["<your address>/32"]'
terraform destroy -var 'admin_cidrs=["<your address>/32"]'   # the same day
```

Delete load balancers made by Kubernetes before `destroy`: Terraform does not know them, and they keep the network from being deleted.

What it costs per hour in Mumbai (AWS price list, December 2026, before tax):

| Part | US$ per hour |
|---|---|
| EKS cluster | 0.100 |
| NAT gateway and its address | 0.061 |
| 2 nodes, t4g.medium | 0.045 |
| Database, db.t4g.micro | 0.021 |
| Disks | about 0.01 |
| **Total** | **about 0.24, or 5.70 for a whole day** |

Traffic, logs and load balancers come on top. A budget e-mail can arrive hours late, so deleting everything the same day is the real limit.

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

Kubernetes, kind, Helm, ArgoCD, Argo Rollouts; Terraform; next: AWS
