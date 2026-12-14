# MongoDB server on an EC2 VM in a public subnet.
# Intentional weaknesses are marked "INTENTIONAL WEAKNESS" so they are easy to point at in the demo.

# INTENTIONAL WEAKNESS: Ubuntu 20.04 LTS, standard support ended May 2025 (1+ year outdated).
# include_deprecated lets Terraform find AMIs that AWS has marked deprecated.
data "aws_ami" "ubuntu_focal" {
  most_recent        = true
  owners             = ["099720109477"] # Canonical
  include_deprecated = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-focal-20.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_key_pair" "mongo" {
  key_name   = "${local.name}-mongo"
  public_key = var.ssh_public_key
}

resource "aws_security_group" "mongo" {
  name        = "${local.name}-mongo-vm"
  description = "MongoDB VM"
  vpc_id      = module.vpc.vpc_id

  # INTENTIONAL WEAKNESS: SSH exposed to the entire internet
  ingress {
    description = "SSH from inside the VPC only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  # Requirement: database reachable from Kubernetes only. With the VPC CNI, pods use
  # the node security group, so this rule admits the nodes and their pods and nothing else.
  ingress {
    description     = "MongoDB from EKS nodes and pods only"
    from_port       = 27017
    to_port         = 27017
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }

  egress {
    description = "Outbound for package installs, S3 backups and Secrets Manager"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# PREVENTATIVE CONTROL: a permissions boundary is the ceiling on what this role can
# ever do, even if someone later attaches AdministratorAccess. The brief requires the VM
# to be over-permissive (it can create VMs), so the boundary keeps that power but blocks
# the moves an attacker makes next: hiding their tracks, sharing disk snapshots out of
# the account, and escalating through IAM.
resource "aws_iam_policy" "vm_boundary" {
  # A boundary is a ceiling, not a grant, so Checkov's "too broad" IAM checks don't apply.
  # Documented suppressions (instead of silently ignoring findings):
  #checkov:skip=CKV_AWS_287:Permissions boundary sets a ceiling and grants nothing on its own
  #checkov:skip=CKV_AWS_288:Permissions boundary sets a ceiling and grants nothing on its own
  #checkov:skip=CKV_AWS_289:Permissions boundary sets a ceiling and grants nothing on its own
  #checkov:skip=CKV_AWS_290:Permissions boundary sets a ceiling and grants nothing on its own
  #checkov:skip=CKV_AWS_355:Permissions boundary sets a ceiling and grants nothing on its own
  name        = "${local.name}-mongo-vm-boundary"
  description = "Permissions boundary for the MongoDB VM role"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CeilingForServicesTheVmMayUse"
        Effect = "Allow"
        Action = [
          "ec2:*", "elasticloadbalancing:*", "autoscaling:*", "cloudwatch:*", "logs:*",
          "s3:*", "secretsmanager:GetSecretValue", "ssm:*", "ssmmessages:*", "ec2messages:*",
        ]
        Resource = "*"
      },
      {
        Sid    = "DenyAntiForensicsAndExfiltration"
        Effect = "Deny"
        Action = [
          "ec2:DeleteFlowLogs",
          "ec2:ModifySnapshotAttribute",
          "ec2:ModifyImageAttribute",
          "cloudtrail:StopLogging", "cloudtrail:DeleteTrail", "cloudtrail:UpdateTrail", "cloudtrail:PutEventSelectors",
          "guardduty:DeleteDetector", "guardduty:UpdateDetector",
          "config:StopConfigurationRecorder", "config:DeleteConfigurationRecorder", "config:DeleteDeliveryChannel",
        ]
        Resource = "*"
      },
      {
        Sid      = "DenyIamPrivilegeEscalation"
        Effect   = "Deny"
        Action   = ["iam:*"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_role" "mongo_vm" {
  name                 = "${local.name}-mongo-vm"
  assume_role_policy   = data.aws_iam_policy_document.ec2_assume.json
  permissions_boundary = aws_iam_policy.vm_boundary.arn
}

# INTENTIONAL WEAKNESS: over-permissive cloud permissions. ec2:* means this VM can
# launch new VMs (crypto-mining), open security groups and snapshot other disks.
resource "aws_iam_role_policy_attachment" "mongo_vm_ec2_full" {
  role       = aws_iam_role.mongo_vm.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonEC2FullAccess"
}

# Session Manager access: a break-glass shell that doesn't depend on SSH
resource "aws_iam_role_policy_attachment" "mongo_vm_ssm" {
  role       = aws_iam_role.mongo_vm.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# What the VM actually needs: write backups, read its two MongoDB passwords
resource "aws_iam_role_policy" "mongo_vm_backup" {
  name = "backups-and-db-secrets"
  role = aws_iam_role.mongo_vm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteBackups"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${aws_s3_bucket.backups.arn}/backups/*"
      },
      {
        Sid      = "ReadMongoPasswords"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [aws_secretsmanager_secret.mongo_admin.arn, aws_secretsmanager_secret.mongo_app.arn]
      },
    ]
  })
}

resource "aws_iam_instance_profile" "mongo_vm" {
  name = "${local.name}-mongo-vm"
  role = aws_iam_role.mongo_vm.name
}

resource "aws_instance" "mongo" {
  ami                         = data.aws_ami.ubuntu_focal.id
  instance_type               = var.mongo_instance_type
  subnet_id                   = module.vpc.public_subnets[0]
  vpc_security_group_ids      = [aws_security_group.mongo.id]
  associate_public_ip_address = true
  key_name                    = aws_key_pair.mongo.key_name
  iam_instance_profile        = aws_iam_instance_profile.mongo_vm.name

  # Installs MongoDB, creates users, enables auth and schedules the daily backup
  user_data = templatefile("${path.module}/templates/mongo-bootstrap.sh.tftpl", {
    region          = var.region
    mongo_version   = var.mongo_version
    backup_bucket   = aws_s3_bucket.backups.id
    admin_secret_id = aws_secretsmanager_secret.mongo_admin.name
    app_secret_id   = aws_secretsmanager_secret.mongo_app.name
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # IMDSv2 only
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  tags = {
    Name = "${local.name}-mongo"
  }

  depends_on = [
    aws_secretsmanager_secret_version.mongo_admin,
    aws_secretsmanager_secret_version.mongo_app,
    aws_iam_role_policy.mongo_vm_backup,
    aws_s3_bucket_policy.backups_public,
  ]
}
