output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "documentdb_cluster_endpoint" {
  description = "Private endpoint for the Student Directory DocumentDB cluster."
  value       = aws_docdb_cluster.student_directory.endpoint
}

output "documentdb_cluster_reader_endpoint" {
  description = "Private reader endpoint for the Student Directory DocumentDB cluster."
  value       = aws_docdb_cluster.student_directory.reader_endpoint
}

output "documentdb_master_secret_arn" {
  description = "Secrets Manager ARN holding the AWS-managed DocumentDB master credentials."
  value       = aws_docdb_cluster.student_directory.master_user_secret[0].secret_arn
}

output "github_actions_ecr_push_role_arn" {
  description = "IAM role ARN for the student-directory GitHub Actions OIDC workflow."
  value       = aws_iam_role.github_actions_ecr_push.arn
}

output "github_actions_eks_deploy_role_arn" {
  description = "IAM role ARN for the student-directory GitHub Actions Helm deployment workflow."
  value       = aws_iam_role.github_actions_eks_deploy.arn
}

output "aws_load_balancer_controller_role_arn" {
  description = "IRSA role ARN used by the AWS Load Balancer Controller in kube-system."
  value       = aws_iam_role.aws_load_balancer_controller.arn
}

output "ecr_frontend_repository_url" {
  description = "ECR repository URL for the Student Directory frontend image."
  value       = aws_ecr_repository.frontend.repository_url
}

output "ecr_backend_repository_url" {
  description = "ECR repository URL for the Student Directory backend image."
  value       = aws_ecr_repository.backend.repository_url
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
