terraform {
  required_version = ">= 1.5.7, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.59, < 7.0"
    }
  }
}

provider "aws" {
  profile               = "second-account"
  region                = var.aws_region
  allowed_account_ids   = [var.aws_account_id]
}

provider "aws" {
  alias                 = "billing"
  profile               = "second-account"
  region                = "us-east-1"
  allowed_account_ids   = [var.aws_account_id]
}
