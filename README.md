# Multi-Tier Cloud Infrastructure (AWS ECS Fargate + Terraform + OIDC)

Production-hardened, three-tier AWS cloud architecture provisioned with Terraform and deployed via keyless GitHub Actions OIDC pipelines.

## Architecture Overview

- **Networking & Tier Isolation (`terraform/main.tf`):** Custom VPC (`10.0.0.0/16`) spanning two Availability Zones with public subnets (ALB, NAT Gateway) and private subnets (ECS Fargate tasks, RDS MySQL). Zero SSH ports or public IPs on compute or database tiers.
- **Container Compute & Registry (`terraform/compute.tf`):** Serverless ECS Fargate cluster running behind an Application Load Balancer with rolling zero-downtime deployments (`50%` min healthy / `200%` max), CloudWatch Container Insights, and an immutable Amazon ECR repository with vulnerability scanning on push.
- **Database Tier (`terraform/database.tf`):** Encrypted RDS MySQL 8.0 instance isolated in private subnets, accessible only from the ECS task security group on port `3306`, with master credentials rotated and managed automatically via AWS Secrets Manager.
- **Remote State Management:** Terraform state stored encrypted in Amazon S3 with native S3 lockfile state locking (`use_lockfile = true`).
- **Keyless CI/CD Delivery (`.github/workflows/deploy.yml`):** Authenticates to AWS using GitHub OIDC (`sts:AssumeRoleWithWebIdentity`—zero static AWS keys), builds and pushes immutable `$GITHUB_SHA`-tagged images to ECR, renders a new ECS task definition, and waits for rolling service stability.

## Repository Structure

    .github/workflows/deploy.yml   # OIDC auth, ECR SHA image build/push, rolling ECS deploy
    app/Dockerfile                 # Hardened Nginx Alpine container with native HEALTHCHECK
    app/index.html                 # Static application frontend
    terraform/main.tf              # S3 remote backend, VPC, subnets, NAT, security groups
    terraform/compute.tf           # ECR, ECS Fargate cluster/service/task def, ALB, CloudWatch
    terraform/database.tf          # Private RDS MySQL 8.0 + Secrets Manager password management
    terraform/variables.tf         # Input variables and immutable image tag configuration
    terraform/outputs.tf           # ALB DNS, VPC/subnet IDs, and sensitive RDS endpoint
    ARCHITECTURE.md                # Detailed network flow, security controls, and CI/CD design
    README.md

## Deployment Prerequisites

1. **Remote State Bucket:** Create S3 bucket `itsfrai-portfolio-tfstate` in `us-east-1` with versioning and default encryption enabled.
2. **GitHub OIDC Trust:** Configure an AWS IAM OIDC Identity Provider for `token.actions.githubusercontent.com` and an IAM role scoped to `repo:ItsFrai/portfolio-project-2:ref:refs/heads/main`.
3. **GitHub Repository Secret:** Set `AWS_OIDC_ROLE_ARN` in **Settings -> Secrets and variables -> Actions**.
