# EKS cluster with worker nodes in the private subnets
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.30"

  name               = "${local.name}-eks"
  kubernetes_version = var.kubernetes_version

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets # requirement: cluster in a private subnet
  control_plane_subnet_ids = module.vpc.private_subnets

  # Public API endpoint so GitHub-hosted runners and the demo laptop can use kubectl.
  # Production: private endpoint only (self-hosted runners), or restrict
  # endpoint_public_access_cidrs to known IP ranges.
  endpoint_public_access  = true
  endpoint_private_access = true

  # Control plane audit logging to CloudWatch Logs (Cloud Native Security requirement)
  enabled_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  # EKS access entries (the modern replacement for the aws-auth ConfigMap)
  # Admins are listed explicitly rather than "whoever runs Terraform", so a laptop run
  # and a pipeline run produce the same access entries and the same KMS key policy.
  enable_cluster_creator_admin_permissions = false
  kms_key_administrators                   = var.cluster_admin_arns
  access_entries = {
    for idx, arn in var.cluster_admin_arns : "admin-${idx}" => {
      principal_arn = arn
      policy_associations = {
        admin = {
          policy_arn   = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }

  addons = {
    vpc-cni                = { before_compute = true }
    eks-pod-identity-agent = { before_compute = true }
    kube-proxy             = {}
    coredns                = {}
  }

  eks_managed_node_groups = {
    default = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = [var.node_instance_type]
      min_size       = 2
      max_size       = 3
      desired_size   = 2
    }
  }
}

# AWS Load Balancer Controller turns the Kubernetes Ingress into an internet-facing ALB.
# It gets AWS permissions through EKS Pod Identity: no OIDC provider to manage, no static keys.
module "aws_lbc_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                            = "${local.name}-aws-lbc"
  attach_aws_lb_controller_policy = true

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
    }
  }
}

resource "helm_release" "aws_lbc" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = var.lbc_chart_version
  namespace  = "kube-system"

  set = [
    {
      name  = "clusterName"
      value = module.eks.cluster_name
    },
    {
      name  = "serviceAccount.name"
      value = "aws-load-balancer-controller"
    },
    {
      name  = "region"
      value = var.region
    },
    {
      name  = "vpcId"
      value = module.vpc.vpc_id
    },
  ]

  # The Pod Identity association must exist before the controller pods start
  depends_on = [module.eks, module.aws_lbc_pod_identity]
}
