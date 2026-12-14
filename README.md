# Multi-Tier AWS Infrastructure (ECS Fargate + Terraform + GitHub OIDC)

A three-tier AWS environment built with Terraform and deployed by a keyless GitHub Actions pipeline. Every push to `main` builds an image tagged with the commit SHA, blocks it on a Trivy scan, pushes it to ECR and does a rolling ECS deploy that rolls back on its own if the new tasks fail health checks.

## Architecture

- **Network (`terraform/main.tf`):** VPC `10.0.0.0/16` across two Availability Zones. Public subnets hold the ALB and a NAT gateway. Private subnets hold the ECS tasks and RDS. Nothing in the private tier has a public IP or an SSH port.
- **Compute (`terraform/compute.tf`):** ECS Fargate service (2 tasks, one per AZ) behind an Application Load Balancer. Rolling deploys run at 50% minimum healthy and 200% maximum, with the **deployment circuit breaker** set to roll back on failure. Container Insights is on, logs go to CloudWatch, and ECR tags are immutable with scan-on-push.
- **Database (`terraform/database.tf`):** encrypted RDS MySQL 8.0 in the private subnets. Only the ECS task security group can reach port 3306. The master password is never in Terraform: `manage_master_user_password = true` makes RDS create it in Secrets Manager and rotate it (every 7 days by default).
- **State:** Terraform state lives encrypted in S3, with native S3 locking (`use_lockfile = true`, Terraform 1.10+), so no DynamoDB table is needed.
- **CI/CD identity (`terraform/github_oidc.tf`):** the GitHub OIDC provider and the deploy role are in Terraform. The role trusts only `repo:ItsFrai/aws-ecs-oidc-release-pipeline:ref:refs/heads/main`. Its policy allows pushing to this one ECR repo, registering task definitions, updating this one service, and passing only the task execution role.
- **Pipeline (`.github/workflows/deploy.yml`):** OIDC login with no stored AWS keys → `docker build` tagged with `$GITHUB_SHA` → Trivy gate (fails on fixable CRITICAL CVEs) → push to ECR → render a new task definition revision with that image → rolling deploy that waits for service stability.

See [ARCHITECTURE.md](ARCHITECTURE.md) for the traffic flow, security groups and the release and rollback design.

## Scope and trade-offs

These are deliberate choices to keep a demo account cheap. A production setup would change them.

- **The app is a static Nginx page and doesn't connect to RDS yet.** The database tier, its network isolation and the Secrets Manager credential are in place for a real app tier. To wire it up, add a `secrets` entry to the container definition pointing at `rds_master_secret_arn`, and give the execution role `secretsmanager:GetSecretValue` on that secret.
- **There's one NAT gateway and RDS is single-AZ.** The VPC and ECS tasks span two AZs, but losing AZ-a would take out outbound traffic and the database. For production, run one NAT gateway per AZ and set `multi_az = true`.
- **HTTP only.** For production, add an ACM certificate and an HTTPS listener.
- **Health checks.** ECS ignores the Dockerfile `HEALTHCHECK` (it's there for local `docker run`). In ECS, the ALB target group check on `/` decides whether a task is healthy.
- **Who owns the task definition.** Terraform creates the first task definition, and CI registers every revision after that. The service has `lifecycle { ignore_changes = [task_definition] }` so a later `terraform apply` doesn't roll back the running image.

## Repository structure

    .github/workflows/deploy.yml   # OIDC auth, build, Trivy gate, ECR push, rolling ECS deploy
    app/Dockerfile                 # Nginx Alpine image serving the static page
    app/index.html                 # Static page
    terraform/main.tf              # S3 backend, VPC, subnets, NAT, route tables, security groups
    terraform/compute.tf           # ECR, ECS cluster/service/task definition, ALB, CloudWatch
    terraform/database.tf          # Private RDS MySQL 8.0 with a Secrets Manager password
    terraform/github_oidc.tf       # GitHub OIDC provider and least-privilege deploy role
    terraform/variables.tf         # Inputs
    terraform/outputs.tf           # ALB DNS, deploy role ARN, RDS endpoint and secret ARN
    ARCHITECTURE.md                # Traffic flow, security controls, release and rollback

## Deploy it

1. **Create the state bucket** `itsfrai-portfolio-tfstate` in `us-east-1`, with versioning and default encryption on. Change `backend "s3"` in `main.tf` if you use your own bucket name.
2. **Apply Terraform** (Terraform 1.10 or later):

   ```bash
   cd terraform
   terraform init
   terraform apply
   # Only if your AWS account already has a GitHub OIDC provider:
   # terraform apply -var create_github_oidc_provider=false
   ```

   Commit the `.terraform.lock.hcl` that `init` creates, so every run uses the same provider versions.
3. **Connect GitHub:** copy the `github_actions_role_arn` output into the repository secret `AWS_OIDC_ROLE_ARN` (Settings → Secrets and variables → Actions).
4. **Push to `main`.** The workflow deploys the first real image. Open the `load_balancer_dns` output in a browser.

**Tear down** with `terraform destroy` when you're done. The NAT gateway, ALB and RDS cost money by the hour.
