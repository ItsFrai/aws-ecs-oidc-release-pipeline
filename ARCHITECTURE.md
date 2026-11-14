# System Architecture & Security Design

## 1. Network & Traffic Flow

    Internet (HTTP :80)
           |
           v
    [Public Subnets: 10.0.1.0/24, 10.0.2.0/24 - Multi-AZ]
       |-- Application Load Balancer (portfolio-project-2-alb)
       |-- NAT Gateway (Outbound ECR/CloudWatch/Secrets pull)
           |
           v  HTTP :80 (ALB SG Only)
    [Private Subnets: 10.0.3.0/24, 10.0.4.0/24 - Multi-AZ]
       |-- ECS Fargate Service (2 Tasks, No Public IP, No SSH)
           |
           v  TCP :3306 (ECS Task SG Only)
    [Private Subnets: DB Subnet Group]
       |-- RDS MySQL 8.0 (Encrypted, Secrets Manager Password)

## 2. Security Controls

- **Zero Bastion / Zero SSH Surface:** Compute runs on serverless ECS Fargate tasks in private subnets with `assign_public_ip = false` and no inbound port `22` rules.
- **Least-Privilege Security Group Chaining:**
  - `alb-sg`: Accepts `0.0.0.0/0` on TCP `80`.
  - `ecs-tasks-sg`: Accepts TCP `80` strictly from `alb-sg`.
  - `rds-sg`: Accepts TCP `3306` strictly from `ecs-tasks-sg`.
- **Zero Static Secrets:**
  - CI/CD uses short-lived STS tokens via GitHub Actions OIDC (`id-token: write`).
  - RDS master credentials use `manage_master_user_password = true` in AWS Secrets Manager rather than plaintext Terraform variables.
- **Immutable Supply Chain:** Amazon ECR enforces `image_tag_mutability = "IMMUTABLE"` and `scan_on_push = true`, preventing tag overwrites (`latest`) and flagging image CVEs automatically.

## 3. Release & Rollback Strategy

1. Every push to `main` builds a container tagged with the exact Git commit SHA (`${{ github.sha }}`).
2. `amazon-ecs-render-task-definition` injects the immutable image URI into a new task definition revision.
3. `amazon-ecs-deploy-task-definition` executes a rolling replacement (`deployment_minimum_healthy_percent = 50`, `deployment_maximum_percent = 200`) and blocks until ALB health checks pass (`wait-for-service-stability: true`). If health checks fail, ECS automatically drains unhealthy tasks and rolls back to the previous task definition revision.
