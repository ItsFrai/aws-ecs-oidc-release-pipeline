# System Architecture & Security Design

## 1. Network & Traffic Flow

    Internet (HTTP :80)
           |
           v
    [Public Subnets: 10.0.1.0/24, 10.0.2.0/24 - Multi-AZ]
       |-- Application Load Balancer (portfolio-project-2-alb)
       |-- NAT Gateway in AZ-a (Outbound ECR/CloudWatch/Secrets pull)
           |
           v  HTTP :80 (ALB SG Only)
    [Private Subnets: 10.0.3.0/24, 10.0.4.0/24 - Multi-AZ]
       |-- ECS Fargate Service (2 Tasks, No Public IP, No SSH)
           |
           v  TCP :3306 (ECS Task SG Only)
    [Private Subnets: DB Subnet Group]
       |-- RDS MySQL 8.0 (Encrypted, Single-AZ, Secrets Manager Password)

## 2. Security Controls

- **Zero Bastion / Zero SSH Surface:** Compute runs on serverless ECS Fargate tasks in private subnets with `assign_public_ip = false` and no inbound port `22` rules.
- **Least-Privilege Security Group Chaining:**
  - `alb-sg`: Accepts `0.0.0.0/0` on TCP `80`.
  - `ecs-tasks-sg`: Accepts TCP `80` strictly from `alb-sg`.
  - `rds-sg`: Accepts TCP `3306` strictly from `ecs-tasks-sg`.
- **Zero Static Secrets:**
  - CI/CD uses short-lived STS credentials from GitHub Actions OIDC (`id-token: write`). The trust policy accepts only `repo:ItsFrai/aws-ecs-oidc-release-pipeline:ref:refs/heads/main`, and the role can only push to this ECR repo and update this ECS service.
  - RDS master credentials use `manage_master_user_password = true` in AWS Secrets Manager rather than plaintext Terraform variables.
- **Immutable Supply Chain:** Amazon ECR enforces `image_tag_mutability = "IMMUTABLE"` and `scan_on_push = true`, which prevents tag overwrites. ECR scanning reports CVEs and doesn't block; the Trivy step in CI is the gate.

## 3. Release & Rollback Strategy

1. Every push to `main` builds an image tagged with the exact Git commit SHA (`${{ github.sha }}`).
2. Trivy scans the image before it leaves the runner. A fixable `CRITICAL` CVE fails the job, so nothing is pushed or deployed.
3. The image is pushed to ECR. The repo uses immutable tags, so a SHA tag can never be overwritten.
4. `amazon-ecs-render-task-definition` puts the new image URI into a new task definition revision.
5. `amazon-ecs-deploy-task-definition` starts a rolling replacement (`deployment_minimum_healthy_percent = 50`, `deployment_maximum_percent = 200`) and waits for the service to be stable (`wait-for-service-stability: true`). New tasks get traffic only after they pass the ALB health check.
6. **Automatic rollback:** the service has `deployment_circuit_breaker { enable = true, rollback = true }`. If new tasks keep failing to start or failing health checks, ECS stops the deployment and goes back to the last task definition that reached steady state. The workflow then fails, because the service never became stable on the new revision.
7. **Manual rollback:** run `aws ecs update-service --task-definition <family>:<previous-revision>`, or revert the commit and let the pipeline redeploy.

## 4. Ownership Boundary (Terraform vs. CI)

Terraform owns the infrastructure and the first task definition. CI owns every task definition revision after that. `aws_ecs_service.web` ignores changes to `task_definition`, so a later `terraform apply` changes infrastructure without rolling back the running image.

## 5. Known Gaps (cost trade-offs, see README)

- One NAT gateway (AZ-a) and single-AZ RDS
- HTTP only, no TLS
- The static app doesn't use the database yet. The Secrets Manager secret ARN is exported for wiring into the task definition.
