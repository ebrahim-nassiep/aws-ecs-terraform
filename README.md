# aws-ecs-terraform

A containerised web service on AWS, built with Terraform: ECS Fargate behind an
Application Load Balancer, PostgreSQL on RDS, and a VPC that keeps everything
except the load balancer off the internet. CI checks every change and, once
connected to an AWS account, plans on pull requests and applies on `main`
through GitHub OIDC (no stored AWS keys).

```mermaid
flowchart LR
  user((Internet)) --> alb[ALB<br/>public subnets]
  subgraph vpc[VPC · 2 AZs]
    alb --> tasks[ECS Fargate tasks<br/>private subnets]
    tasks --> rds[(RDS PostgreSQL 16<br/>private subnets)]
    tasks --> nat[NAT gateway] --> igw[Internet gateway]
  end
  sm[Secrets Manager] -. DB password at task start .-> tasks
```

## Layout

| Path | What it is |
|---|---|
| `bootstrap/` | One-time: encrypted, versioned S3 state bucket and the GitHub OIDC role for CI |
| `modules/network` | VPC, public/private subnets across two AZs, NAT (single for dev, per-AZ option) |
| `modules/database` | RDS PostgreSQL, encrypted, backups, password managed by RDS in Secrets Manager |
| `modules/service` | ALB (optional HTTPS with redirect), ECS cluster, Fargate service, logs, CPU autoscaling |
| `envs/dev` | The dev environment composing the three modules |
| `.github/workflows/terraform.yml` | fmt, validate, tflint on every PR; plan/apply when AWS is configured |

## Design decisions

- **No secrets in code, tfvars or state.** RDS generates and rotates the master
  password in Secrets Manager (`manage_master_user_password`); ECS injects it into
  the container at start. The task execution role can read only that one secret.
- **Least exposure.** Only the ALB accepts traffic from the internet. Tasks accept
  traffic only from the ALB's security group; the database only from the tasks'.
- **S3-native state locking** (`use_lockfile`, Terraform 1.10+) instead of a
  DynamoDB lock table. The state bucket is versioned, KMS-encrypted and
  `prevent_destroy`.
- **Safe deploys.** The ECS deployment circuit breaker rolls back a release whose
  tasks fail health checks. Autoscaling owns the task count after the first apply.
- **Cost-aware dev.** One NAT gateway, `db.t4g.micro`, single-AZ RDS. For
  production: `single_nat_gateway = false`, `multi_az = true`, keep
  `deletion_protection = true`.
- **CI without long-lived credentials.** GitHub Actions assumes an IAM role via
  OIDC, restricted to this repository.

## Usage

Requires Terraform ≥ 1.10 and AWS credentials.

```bash
# 1. One-time bootstrap (local state)
cd bootstrap
terraform init
terraform apply -var state_bucket=<unique-bucket-name> -var github_repo=<owner>/<repo>

# 2. Dev environment
cd ../envs/dev
cp backend.hcl.example backend.hcl   # set your bucket name
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform output url
```

To deploy from CI, set repository variables `AWS_ROLE_ARN` (the bootstrap output)
and `TF_STATE_BUCKET`, and create a `dev` environment with required reviewers so
applies on `main` wait for approval.

Tear down with `terraform destroy` in `envs/dev`. Running costs while up are
mainly the NAT gateway, the ALB and RDS.
