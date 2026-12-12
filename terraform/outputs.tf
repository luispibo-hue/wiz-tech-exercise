output "region" {
  value = var.region
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "kubeconfig_command" {
  description = "Run this to point kubectl at the cluster"
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region}"
}

output "ecr_repository_url" {
  value = aws_ecr_repository.tasky.repository_url
}

output "mongo_public_ip" {
  value = aws_instance.mongo.public_ip
}

output "mongo_private_ip" {
  value = aws_instance.mongo.private_ip
}

output "ssh_command" {
  value = "ssh -i ~/.ssh/wiz-exercise ubuntu@${aws_instance.mongo.public_ip}"
}

output "backup_bucket" {
  value = aws_s3_bucket.backups.id
}

output "backup_bucket_public_url" {
  description = "Open in a browser: anyone can list the backups"
  value       = "https://${aws_s3_bucket.backups.bucket_regional_domain_name}/"
}

output "audit_bucket" {
  value = aws_s3_bucket.audit.id
}

output "mongodb_uri_secret_name" {
  value = aws_secretsmanager_secret.mongodb_uri.name
}

output "mongo_admin_secret_name" {
  value = aws_secretsmanager_secret.mongo_admin.name
}
