# Bucket for the daily MongoDB backups.
# INTENTIONAL WEAKNESS (brief): anyone on the internet can list and download the backups.
resource "aws_s3_bucket" "backups" {
  bucket        = "${local.name}-mongo-backups-${local.account_id}-${local.suffix}"
  force_destroy = true # lab: allow terraform destroy even with backups inside
}

resource "aws_s3_bucket_ownership_controls" "backups" {
  bucket = aws_s3_bucket.backups.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backups" {
  bucket = aws_s3_bucket.backups.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# INTENTIONAL WEAKNESS: bucket-level Block Public Access switched off
resource "aws_s3_bucket_public_access_block" "backups" {
  bucket = aws_s3_bucket.backups.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

# INTENTIONAL WEAKNESS: public read and public listing
resource "aws_s3_bucket_policy" "backups_public" {
  bucket = aws_s3_bucket.backups.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PublicList"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.backups.arn
      },
      {
        Sid       = "PublicRead"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.backups.arn}/*"
      },
    ]
  })

  # Turn on the detective controls first, so making the bucket public is itself
  # recorded by CloudTrail and raised by GuardDuty (live evidence for the demo).
  depends_on = [
    aws_s3_bucket_public_access_block.backups,
    aws_cloudtrail.this,
    aws_guardduty_detector.this,
  ]
}
