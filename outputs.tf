output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_region" {
  description = "AWS Region containing the cluster."
  value       = var.aws_region
}

output "vpc_id" {
  description = "VPC created for the cluster."
  value       = module.vpc.vpc_id
}

output "monthly_budget_name" {
  description = "Account-wide AWS Budget created for email alerts."
  value       = aws_budgets_budget.monthly_cost.name
}
