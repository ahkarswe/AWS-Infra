data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "github_actions_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:ahkarswe/student-directory:ref:refs/heads/main"]
    }
  }
}

data "aws_iam_policy_document" "github_actions_ecr_push" {
  statement {
    sid       = "GetECRAuthorizationToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PushStudentDirectoryImages"
    effect = "Allow"
    actions = [
      "ecr:BatchGetImage",
      "ecr:BatchCheckLayerAvailability",
      "ecr:CompleteLayerUpload",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [
      aws_ecr_repository.frontend.arn,
      aws_ecr_repository.backend.arn,
    ]
  }
}

data "aws_iam_policy_document" "github_actions_eks_deploy" {
  statement {
    sid       = "DescribeStudentDirectoryCluster"
    effect    = "Allow"
    actions   = ["eks:DescribeCluster"]
    resources = ["arn:aws:eks:${var.aws_region}:${var.aws_account_id}:cluster/${var.cluster_name}"]
  }

  statement {
    sid       = "TemporarilyAllowRunnerToReachClusterEndpoint"
    effect    = "Allow"
    actions   = ["eks:UpdateClusterConfig"]
    resources = ["arn:aws:eks:${var.aws_region}:${var.aws_account_id}:cluster/${var.cluster_name}"]

    condition {
      test     = "Bool"
      variable = "eks:endpointPublicAccess"
      values   = ["true"]
    }

    condition {
      test     = "Bool"
      variable = "eks:endpointPrivateAccess"
      values   = ["true"]
    }
  }
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)

  common_tags = {
    Project     = "student-directory"
    Environment = "development"
    ManagedBy   = "Terraform"
  }
}

module "vpc" {
  source = "https://github.com/terraform-aws-modules/terraform-aws-vpc/archive/refs/tags/v6.8.0.tar.gz//terraform-aws-vpc-6.8.0"

  name = "${var.cluster_name}-vpc"
  cidr = "10.20.0.0/16"

  azs             = local.azs
  private_subnets = ["10.20.1.0/24", "10.20.2.0/24"]
  public_subnets  = ["10.20.101.0/24", "10.20.102.0/24"]

  enable_nat_gateway     = true
  single_nat_gateway     = true
  one_nat_gateway_per_az = false

  public_subnet_tags = {
    "kubernetes.io/role/elb" = "1"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = "1"
  }

  tags = merge(local.common_tags, {
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  })
}

module "eks" {
  source = "https://github.com/terraform-aws-modules/terraform-aws-eks/archive/refs/tags/v21.30.2.tar.gz//terraform-aws-eks-21.30.2"

  name               = var.cluster_name
  kubernetes_version = var.cluster_version

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  control_plane_subnet_ids = module.vpc.private_subnets

  endpoint_public_access       = true
  endpoint_private_access      = true
  endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs

  authentication_mode = "API"
  access_entries = {
    terraform_operator = {
      principal_arn = data.aws_caller_identity.current.arn
      policy_associations = {
        cluster_admin = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }

  addons = {
    coredns    = { most_recent = true }
    kube-proxy = { most_recent = true }
    vpc-cni    = { most_recent = true, before_compute = true }
  }

  eks_managed_node_groups = {
    default = {
      name                     = "sd-eks-nodes"
      iam_role_name            = "sd-eks-node-role"
      iam_role_use_name_prefix = false
      instance_types           = var.node_instance_types
      ami_type                 = "AL2023_x86_64_STANDARD"
      capacity_type            = "ON_DEMAND"

      min_size     = var.node_min_size
      desired_size = var.node_desired_size
      max_size     = var.node_max_size
    }
  }

  tags = local.common_tags
}

resource "aws_security_group" "documentdb" {
  name_prefix = "${var.cluster_name}-docdb-"
  description = "Allow DocumentDB traffic only from the EKS worker nodes."
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "MongoDB protocol from EKS worker nodes"
    from_port       = 27017
    to_port         = 27017
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    created_by       = "documentdb-skill"
    generation_model = "gpt-6"
  })
}

resource "aws_docdb_subnet_group" "student_directory" {
  name        = "student-directory-docdb"
  description = "Private subnets for the Student Directory DocumentDB cluster."
  subnet_ids  = module.vpc.private_subnets

  tags = merge(local.common_tags, {
    created_by       = "documentdb-skill"
    generation_model = "gpt-6"
  })
}

resource "aws_docdb_cluster" "student_directory" {
  cluster_identifier          = "student-directory-docdb"
  engine                      = "docdb"
  engine_version              = "8.0.0"
  master_username             = "sdadmin"
  manage_master_user_password = true
  db_subnet_group_name        = aws_docdb_subnet_group.student_directory.name
  vpc_security_group_ids      = [aws_security_group.documentdb.id]
  storage_encrypted           = true
  backup_retention_period     = 1
  deletion_protection         = false
  skip_final_snapshot         = true
  serverless_v2_scaling_configuration {
    min_capacity = 0.5
    max_capacity = 1
  }

  tags = merge(local.common_tags, {
    created_by       = "documentdb-skill"
    generation_model = "gpt-6"
  })
}

resource "aws_docdb_cluster_instance" "student_directory" {
  identifier         = "student-directory-docdb-1"
  cluster_identifier = aws_docdb_cluster.student_directory.id
  instance_class     = "db.serverless"
  engine             = aws_docdb_cluster.student_directory.engine
  promotion_tier     = 0

  tags = merge(local.common_tags, {
    created_by       = "documentdb-skill"
    generation_model = "gpt-6"
  })
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  tags = local.common_tags
}

resource "aws_iam_role" "github_actions_ecr_push" {
  name                 = "StudentDirectoryGitHubECRPush"
  assume_role_policy   = data.aws_iam_policy_document.github_actions_assume_role.json
  max_session_duration = 3600

  tags = local.common_tags
}

resource "aws_iam_policy" "github_actions_ecr_push" {
  name        = "StudentDirectoryGitHubECRPush"
  description = "Allow the student-directory GitHub Actions workflow to push images to its ECR repositories."
  policy      = data.aws_iam_policy_document.github_actions_ecr_push.json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "github_actions_ecr_push" {
  role       = aws_iam_role.github_actions_ecr_push.name
  policy_arn = aws_iam_policy.github_actions_ecr_push.arn
}

resource "aws_iam_role" "github_actions_eks_deploy" {
  name                 = "StudentDirectoryGitHubEKSDeploy"
  assume_role_policy   = data.aws_iam_policy_document.github_actions_assume_role.json
  max_session_duration = 3600

  tags = local.common_tags
}

resource "aws_iam_policy" "github_actions_eks_deploy" {
  name        = "StudentDirectoryGitHubEKSDeploy"
  description = "Allow the Student Directory GitHub workflow to update its EKS API allowlist and describe its cluster."
  policy      = data.aws_iam_policy_document.github_actions_eks_deploy.json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "github_actions_eks_deploy" {
  role       = aws_iam_role.github_actions_eks_deploy.name
  policy_arn = aws_iam_policy.github_actions_eks_deploy.arn
}

resource "aws_eks_access_entry" "github_actions_eks_deploy" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.github_actions_eks_deploy.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "github_actions_eks_deploy" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.github_actions_eks_deploy.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["student-directory"]
  }

  depends_on = [aws_eks_access_entry.github_actions_eks_deploy]
}

data "aws_iam_policy_document" "aws_load_balancer_controller_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(module.eks.cluster_oidc_issuer_url, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(module.eks.cluster_oidc_issuer_url, "https://", "")}:sub"
      values   = ["system:serviceaccount:kube-system:aws-load-balancer-controller"]
    }
  }
}

resource "aws_iam_role" "aws_load_balancer_controller" {
  name               = "AWSLoadBalancerControllerRole"
  assume_role_policy = data.aws_iam_policy_document.aws_load_balancer_controller_assume_role.json

  tags = local.common_tags
}

resource "aws_iam_policy" "aws_load_balancer_controller" {
  name        = "AWSLoadBalancerControllerIAMPolicy-v3-7-1"
  description = "Official AWS Load Balancer Controller v3.7.1 policy."
  policy      = file("${path.module}/policies/aws-load-balancer-controller-v3.7.1.json")

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "aws_load_balancer_controller" {
  role       = aws_iam_role.aws_load_balancer_controller.name
  policy_arn = aws_iam_policy.aws_load_balancer_controller.arn
}

resource "aws_ecr_repository" "frontend" {
  name                 = "student-directory-frontend"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = local.common_tags
}

resource "aws_ecr_repository" "backend" {
  name                 = "student-directory-backend"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = local.common_tags
}

# AWS Budgets is operated in us-east-1. This is an account-wide alert budget,
# separate from any budgets that already exist in the account.
resource "aws_budgets_budget" "monthly_cost" {
  provider = aws.billing

  name         = "student-directory-eks-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_alert_email]
  }
}
