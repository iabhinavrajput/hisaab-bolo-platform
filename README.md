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
- [ ] App runs correctly with more than one replica
- [ ] Helm chart
- [ ] ArgoCD on kind, with dev, staging and production
- [ ] Canary releases with automatic rollback
- [ ] Terraform for VPC, EKS, RDS and IAM, with a plan on every pull request
- [ ] One full run on EKS, then `terraform destroy`

## Tools

Kubernetes, kind, Helm, ArgoCD, Argo Rollouts, Terraform, AWS
