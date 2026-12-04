# Student Directory EKS Infrastructure

Terraform for a small development EKS cluster in AWS account `708495056044`, Region `ap-southeast-1`.

## What it creates

- A VPC in two Availability Zones, with public and private subnets.
- One NAT Gateway shared by the private subnets to reduce networking cost. This is less resilient than one NAT Gateway per AZ.
- An EKS cluster on Kubernetes `1.37`, with private and public API endpoints.
- A managed node group with two `t3.medium` nodes by default, scaling up to three, using Amazon Linux 2023.
- A private Amazon DocumentDB 8.0 Serverless v2 cluster with one `db.serverless` instance in the private subnets.
- A DocumentDB security group that permits TCP port 27017 only from the EKS node security group.
- An AWS-managed DocumentDB master password stored in Secrets Manager.
- Two private ECR repositories for the frontend and backend container images.
- A GitHub Actions OIDC provider and a repository/branch-scoped IAM role that can push only to those ECR repositories.
- A separate GitHub Actions OIDC role for Helm deployment, with EKS API access configuration permissions scoped to this cluster and Kubernetes administrator access scoped to the `student-directory` namespace.
- An IRSA role and the upstream AWS Load Balancer Controller v3.7.1 IAM policy, scoped to its `kube-system/aws-load-balancer-controller` service account.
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

The Terraform configuration manages the EKS infrastructure, DocumentDB, ECR repositories, and GitHub Actions publishing role. Keep the Terraform state private and backed up; this repository ignores local state and plan files.

## Public ALB ingress

The AWS Load Balancer Controller uses IRSA with the policy in `policies/aws-load-balancer-controller-v3.7.1.json`. The Student Directory Helm chart creates an internet-facing ALB in the tagged public subnets and forwards HTTP traffic to the internal gateway service. The ALB currently has an AWS DNS name and HTTP listener on port 80; HTTPS requires a domain and ACM certificate. ALBs incur hourly and load-balancer-capacity charges while they exist; see [AWS Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/).

## DocumentDB settings

The database uses DocumentDB Serverless v2 with a capacity range of `0.5` to `1` DCU. It is private to the VPC, and only EKS worker nodes can connect on port `27017`. The master password is generated and managed by AWS in Secrets Manager; do not put the password in Terraform variables, Kubernetes manifests, or GitHub secrets. The Terraform output `documentdb_master_secret_arn` identifies that secret without printing its value.

Deletion protection is disabled as requested for this test deployment. `skip_final_snapshot = true` means `terraform destroy` permanently deletes the database and its data without retaining a final snapshot. The database is empty now, but take a manual snapshot first if you later need to preserve test data. Automated backups are configured for one day and are removed with the cluster.

## GitHub Actions image publishing

The Student Directory repository workflow `.github/workflows/publish-ecr.yml` uses GitHub's OIDC token to assume `StudentDirectoryGitHubECRPush` for image publishing and `StudentDirectoryGitHubEKSDeploy` for Helm deployment in account `708495056044`. Both role trust policies are limited to `ahkarswe/student-directory` on the `main` branch. Neither role needs long-lived AWS keys. The image role can push only to the frontend and backend ECR repositories. The deploy role can describe this EKS cluster and temporarily update its public API CIDR allowlist; its Kubernetes access is limited to the `student-directory` namespace.

The Helm deployment job is disabled until the GitHub repository variable `EKS_DEPLOY_ENABLED` is set to `true`. Before enabling it, create the `student-directory` Kubernetes namespace and the `student-directory-runtime` Secret once from a trusted machine that can reach the EKS API. On deployment, the workflow adds only the GitHub runner's current IPv4 `/32` to the existing API allowlist and removes it at the end of the job. If a job is forcibly terminated before its cleanup step, inspect and remove the stale runner CIDR manually.

On each push to `main`, the workflow builds both Docker images and pushes them to:

- `708495056044.dkr.ecr.ap-southeast-1.amazonaws.com/student-directory-frontend:<commit-sha>`
- `708495056044.dkr.ecr.ap-southeast-1.amazonaws.com/student-directory-backend:<commit-sha>`

To provision these resources from a fresh checkout, follow the same identity verification and `terraform init` / plan review steps above, then apply only after checking the plan. The ECR repositories use AES-256 encryption and scan images on push. ECR storage and data transfer are usage-billed; remove old images or configure a lifecycle policy if storage grows.

## Cost notes

An EKS cluster on a standard-support Kubernetes version has a control-plane fee of `$0.10` per hour (about `$73` for a 730-hour month), before EC2 worker nodes, NAT Gateway hours and traffic, EBS volumes, public IPv4 addresses, data transfer, and other services. DocumentDB Serverless still incurs compute cost at its configured minimum of `0.5` DCU, plus storage, I/O, backups, and data transfer. The internet-facing ALB also incurs hourly and LCU charges. These charges vary by Region and usage. AWS credits are eligibility- and expiration-limited; a budget sends alerts but does not stop spending or guarantee charges stay within remaining credits. Review current AWS pricing and billing before leaving the resources running.

The account currently has a separate `$30` monthly budget and a `$1` zero-spend budget. The `$1` budget already sends email to `ahkarswe@gmail.com`; this Terraform budget is an additional `$250` monthly account-wide alert by default. AWS Budgets can take time to evaluate and do not enforce a spending cap.

## Destroying later

After testing, use `terraform destroy` from this directory when you want Terraform-managed resources removed. Because DocumentDB deletion protection is disabled and final snapshots are skipped, this permanently deletes all database data. Kubernetes load balancers, persistent volumes, or resources created outside Terraform may need separate cleanup. Verify the destroy plan first.
