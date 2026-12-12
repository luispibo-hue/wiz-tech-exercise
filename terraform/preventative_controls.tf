# PREVENTATIVE CONTROLS (account and region wide)
# Chosen so they don't break the weaknesses the brief requires. The third one, the
# permissions boundary on the VM role, lives in mongo_vm.tf.
#
# Not possible in a single lab account (worth saying in the presentation): Service
# Control Policies need AWS Organizations, and account-level S3 Block Public Access
# would contradict the required public bucket.

# Every new EBS volume and snapshot in this region is encrypted, whoever creates it
resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}

# New instances default to IMDSv2, which blocks SSRF-style credential theft
resource "aws_ec2_instance_metadata_defaults" "this" {
  http_tokens = "required"
}
