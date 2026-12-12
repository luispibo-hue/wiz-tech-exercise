# Two-AZ VPC:
#   public subnets  (10.0.0.0/24, 10.0.1.0/24)   -> internet-facing ALB and the MongoDB VM
#   private subnets (10.0.10.0/24, 10.0.11.0/24) -> EKS worker nodes and pods (no public IPs)
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.9"

  name = "${local.name}-vpc"
  cidr = var.vpc_cidr
  azs  = local.azs

  public_subnets  = [for i, az in local.azs : cidrsubnet(var.vpc_cidr, 8, i)]
  private_subnets = [for i, az in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 10)]

  # Private nodes reach the internet (image pulls, AWS APIs) through a NAT gateway.
  # One NAT keeps the lab cheap; production would use one per AZ.
  enable_nat_gateway   = true
  single_nat_gateway   = true
  enable_dns_hostnames = true
  enable_dns_support   = true

  # Tags the AWS Load Balancer Controller uses to choose subnets for load balancers
  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }

  # Detective/forensic control: VPC flow logs to CloudWatch Logs
  enable_flow_log                                 = true
  create_flow_log_cloudwatch_log_group            = true
  create_flow_log_cloudwatch_iam_role             = true
  flow_log_cloudwatch_log_group_retention_in_days = 7
}
