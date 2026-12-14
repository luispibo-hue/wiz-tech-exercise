variable "region" {
  description = "AWS region to deploy into (use the region your CloudLabs account allows)."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Short name used as a prefix for every resource. The app pipeline uses the same value."
  type        = string
  default     = "wizex"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Use the newest version the EKS console offers."
  type        = string
  default     = "1.34"
}

variable "node_instance_type" {
  description = "Instance type for the EKS managed node group."
  type        = string
  default     = "t3.medium"
}

variable "mongo_instance_type" {
  description = "Instance type for the MongoDB VM."
  type        = string
  default     = "t3.small"
}

variable "mongo_version" {
  description = "MongoDB major version. 6.0 reached end of life in July 2025, so it is more than a year out of date."
  type        = string
  default     = "6.0"
}

variable "ssh_public_key" {
  description = "Public SSH key for the MongoDB VM (contents of ~/.ssh/wiz-exercise.pub)."
  type        = string
}

variable "cluster_admin_arns" {
  description = <<-EOT
    IAM principals that get EKS cluster-admin and administer the cluster's KMS key.
    List both your lab user (or role) and the GitHub Actions role, and use the same list
    in the CLUSTER_ADMIN_ARNS repo variable, so local and pipeline runs match.
  EOT
  type        = list(string)

  validation {
    condition     = length(var.cluster_admin_arns) > 0
    error_message = "List at least one admin: your lab user and the GitHub Actions role."
  }
}

variable "lbc_chart_version" {
  description = "Helm chart version of the AWS Load Balancer Controller (see github.com/aws/eks-charts)."
  type        = string
  default     = "3.7.1"
}

variable "enable_guardduty" {
  description = "Create a GuardDuty detector. Set false if the account already has one in this region."
  type        = bool
  default     = true
}

variable "enable_config" {
  description = "Create an AWS Config recorder and rules. Set false if the account already has a recorder in this region."
  type        = bool
  default     = true
}

variable "enable_security_hub" {
  description = "Enable Security Hub with the AWS Foundational Security Best Practices standard. Needs AWS Config."
  type        = bool
  default     = false
}
