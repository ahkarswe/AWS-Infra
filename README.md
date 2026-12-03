# Student Directory EKS Infrastructure

Terraform for a small development EKS cluster in AWS account `708495056044`, Region `ap-southeast-1`.

## What it creates

- A VPC in two Availability Zones, with public and private subnets.
- One NAT Gateway shared by the private subnets to reduce networking cost. This is less resilient than one NAT Gateway per AZ.
- An EKS cluster on Kubernetes `1.37`, with private and public API endpoints.
- A managed node group with two `t3.medium` nodes by default, scaling up to three, using Amazon Linux 2023.
- A monthly, account-wide AWS Budget with alerts at 80% actual spend, 100% actual spend, and 100% forecasted spend, sent to `ahkarswe@gmail.com`.

The AWS provider explicitly uses the local AWS CLI profile `second-account` and refuses to run against any account other than `708495056044`. The budget is configured with the `us-east-1` provider, where the AWS Budgets API operates.

## Before applying

1. Confirm the AWS CLI profile works: `aws sts get-caller-identity --profile second-account`.
2. Copy `terraform.tfvars.example` to `terraform.tfvars` and replace `YOUR_PUBLIC_IP/32` with your current public IP CIDR. Do not open the Kubernetes API to `0.0.0.0/0`.
3. Review the monthly budget amount and the infrastructure plan. AWS Budgets send alerts; they do not stop or delete billable resources.
4. Initialize and review the plan before deciding whether to create anything:

   ```bash
   terraform init
   terraform plan
   ```

This folder only contains Terraform source. No resources have been created by writing these files.

## Cost notes

An EKS cluster on a standard-support Kubernetes version has a control-plane fee of `$0.10` per hour (about `$73` for a 730-hour month), before EC2 worker nodes, NAT Gateway hours and traffic, EBS volumes, public IPv4 addresses, data transfer, and other services. These additional charges vary with usage and current regional prices. Keeping the cluster running continuously is not free. Review the plan and AWS Pricing Calculator before applying.

The account currently has a separate `$30` monthly budget and a `$1` zero-spend budget. The `$1` budget already sends email to `ahkarswe@gmail.com`; this Terraform budget is an additional `$250` monthly account-wide alert by default. AWS Budgets can take time to evaluate and do not enforce a spending cap.

## Destroying later

After deploying, use `terraform destroy` from this directory when you want Terraform-managed resources removed. Kubernetes load balancers, persistent volumes, or resources created outside Terraform may need separate cleanup. Verify the destroy plan first.
