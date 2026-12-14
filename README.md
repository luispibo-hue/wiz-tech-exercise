# Wiz technical exercise: two-tier app on AWS

A containerised todo app ([tasky](https://github.com/jeffthorne/tasky), MIT) on Amazon EKS, backed by
MongoDB on an EC2 VM, deployed entirely by Terraform and GitHub Actions. The environment contains the
**intentional weaknesses** the exercise requires, plus preventative, detective and audit controls that
surface them. Every weakness is marked `INTENTIONAL WEAKNESS` in the code.

```
Internet ──> ALB (public subnets) ──> tasky pods on EKS (private subnets) ──> MongoDB VM (public subnet)
                                                                                 │ daily mongodump
                                                                                 ▼
                                                                    S3 bucket (public read + list)
```

## Repository layout

| Path | What it is |
|---|---|
| `bootstrap/bootstrap.sh` | One-time: Terraform state bucket, GitHub OIDC role, `backend.hcl` |
| `terraform/` | All AWS infrastructure (VPC, EKS, VM, S3, ECR, Secrets Manager, security controls) |
| `terraform/templates/mongo-bootstrap.sh.tftpl` | VM user data: installs MongoDB, creates users, enables auth, schedules backups |
| `app/` | tasky source, `Dockerfile`, `wizexercise.txt` |
| `k8s/` | Namespace, RBAC, Deployment, Service, Ingress (applied with kustomize) |
| `.github/workflows/infra.yml` | Pipeline 1: Checkov scan, Terraform plan, approved apply |
| `.github/workflows/app.yml` | Pipeline 2: build, Trivy scan, SBOM, push to ECR, deploy, verify |
| `.github/workflows/destroy.yml` | Manual teardown |
| `scripts/attack-sim-vm.sh` | Safe attack simulation from the VM (dry runs only) |
| `docs/DEMO.md` | Copy-paste commands for the live demo |

## Requirements map

| Requirement | Where |
|---|---|
| VM on 1+ year outdated Linux | Ubuntu 20.04, `terraform/mongo_vm.tf` |
| SSH open to the internet | `aws_security_group.mongo` |
| VM has over-permissive cloud rights (can create VMs) | `AmazonEC2FullAccess` on the VM role |
| MongoDB 1+ year outdated | MongoDB 6.0 (EOL July 2025), `var.mongo_version` |
| DB reachable from Kubernetes only, auth required | SG rule from the EKS node SG; `authorization: enabled` |
| Daily automated backup to object storage | cron + `mongodump` + `aws s3 cp` in the user data |
| Bucket allows public read and list | `terraform/backups.tf` |
| Container image built by me | `app/Dockerfile`, built in `app.yml` |
| EKS in a private subnet | `subnet_ids = module.vpc.private_subnets` |
| MongoDB access via a Kubernetes env var | `MONGODB_URI` from the `tasky-env` Secret |
| `wizexercise.txt` in the image, proven | Dockerfile `COPY`; checked in CI and with `kubectl exec` |
| App has cluster-wide admin | `k8s/rbac.yaml` |
| Exposed via Ingress and a cloud LB | `k8s/ingress.yaml` + AWS Load Balancer Controller |
| **DevSecOps:** VCS, 2 pipelines, repo and pipeline security | GitHub, `infra.yml`, `app.yml`, Checkov, Trivy, Dependabot, branch protection, SHA-pinned actions, OIDC |
| **Cloud native security:** audit logging | CloudTrail (multi-region, log validation) + EKS control plane logs |
| Preventative controls | EBS encryption by default, IMDSv2 by default, permissions boundary on the VM role, Pod Security Admission |
| Detective controls | GuardDuty, AWS Config rules, VPC flow logs, ECR scan on push (Security Hub optional) |

## Quick start

**Before you start the lab clock:** create an empty GitHub repo, push this code, and have
`aws`, `terraform` (1.10+), `kubectl` and `git` installed locally.

```bash
# 0. SSH key for the VM
ssh-keygen -t ed25519 -f ~/.ssh/wiz-exercise -N ""

# 1. Load the CloudLabs AWS credentials, then check what already exists in the account
aws sts get-caller-identity
aws guardduty list-detectors
aws configservice describe-configuration-recorders
aws cloudtrail describe-trails --query 'trailList[].Name'

# 2. Bootstrap state bucket + GitHub OIDC role
./bootstrap/bootstrap.sh luispibo-hue/wiz-tech-exercise us-east-1 wizex

# 3a. First deploy locally (fastest feedback)
cd terraform
cp terraform.tfvars.example terraform.tfvars   # paste your public key, your user ARN and the CI role ARN
terraform init -backend-config=backend.hcl
terraform apply

# 3b. ...then let the pipelines take over: set the repo variables printed by bootstrap.sh,
#     create the "production" environment with yourself as required reviewer, push to main.
```

If GuardDuty or Config already exist in the account, set `enable_guardduty` / `enable_config` to `false`.

## GitHub settings to turn on (repository security)

- **Branch protection on `main`:** require a pull request, require the `IaC security scan` and `Terraform plan` checks
- **Environment `production`:** required reviewer = you (manual approval before apply and deploy)
- **Secret scanning + push protection** and **Dependabot alerts** (free on public repos)
- **Code scanning:** SARIF from Checkov and Trivy appears in the Security tab on public repos (or with GitHub Advanced Security)
- Actions are pinned to full commit SHAs: after the March 2026 trivy-action tag hijack, version tags alone aren't trusted

## Teardown

Delete the app first so the controller removes the ALB, then destroy:

```bash
kubectl delete namespace tasky --wait
cd terraform && terraform destroy
```

Or run the **destroy** workflow and type `destroy`.

## Known trade-offs (talk track)

- Public EKS endpoint so hosted runners can deploy; production would be private with self-hosted runners.
- Pipeline role has AdministratorAccess for simplicity; production would scope it and use a boundary.
- Scanners run in report-only mode because the brief requires an insecure stack; one variable flips them to blocking.
- HTTP only; production adds an ACM certificate and HTTPS redirect on the ALB.
- tasky logs its full MongoDB connection string on startup (credential leak in logs): a code-level finding.
