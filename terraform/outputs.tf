output "load_balancer_dns" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "IDs of the public subnets"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "IDs of the private subnets"
  value       = aws_subnet.private[*].id
}

output "rds_endpoint" {
  description = "RDS database endpoint"
  value       = aws_db_instance.main.endpoint
  sensitive   = true
}

output "github_actions_role_arn" {
  description = "Set this as the AWS_OIDC_ROLE_ARN repository secret"
  value       = aws_iam_role.github_actions.arn
}

output "rds_master_secret_arn" {
  description = "Secrets Manager secret holding the RDS master password"
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}
