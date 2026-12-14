#!/usr/bin/env bash
# One-time setup, run from your laptop with the CloudLabs AWS credentials loaded.
# Creates what Terraform can't create for itself:
#   1. An S3 bucket for Terraform state (versioned, encrypted, private)
#   2. GitHub OIDC trust + an IAM role GitHub Actions can assume (no long-lived keys)
#   3. backend.hcl for local terraform init
#
# Usage:  ./bootstrap/bootstrap.sh <github-owner>/<repo> [region] [project]
#   e.g.  ./bootstrap/bootstrap.sh luispibo-hue/wiz-tech-exercise us-east-1 wizex
set -euo pipefail

REPO="${1:?usage: bootstrap.sh <github-owner>/<repo> [region] [project]}"
REGION="${2:-us-east-1}"
PROJECT="${3:-wizex}"

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
STATE_BUCKET="${PROJECT}-tfstate-${ACCOUNT_ID}-${REGION}"
ROLE_NAME="${PROJECT}-github-actions"
OIDC_URL="token.actions.githubusercontent.com"
OIDC_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/${OIDC_URL}"

echo "Account: $ACCOUNT_ID   Region: $REGION   Repo: $REPO"

# ---------- 1. Terraform state bucket ----------
if aws s3api head-bucket --bucket "$STATE_BUCKET" 2>/dev/null; then
  echo "State bucket exists: $STATE_BUCKET"
else
  echo "Creating state bucket: $STATE_BUCKET"
  if [ "$REGION" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "$STATE_BUCKET" --region "$REGION"
  else
    aws s3api create-bucket --bucket "$STATE_BUCKET" --region "$REGION" \
      --create-bucket-configuration LocationConstraint="$REGION"
  fi
fi
aws s3api put-bucket-versioning --bucket "$STATE_BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$STATE_BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$STATE_BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# ---------- 2. GitHub OIDC provider + role ----------
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
  echo "GitHub OIDC provider exists"
else
  echo "Creating GitHub OIDC provider"
  aws iam create-open-id-connect-provider \
    --url "https://${OIDC_URL}" \
    --client-id-list sts.amazonaws.com \
    --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 1c58a3a8518e8759bf075b76b750d4f2df264fcd
fi

# Only workflows from this repository can assume the role.
# Repos created after 15 July 2026 get GitHub's immutable OIDC subject, which pins the numeric
# owner and repo IDs (repo:OWNER@OWNER_ID/REPO@REPO_ID:...). A deleted and re-created repo with
# the same name gets new IDs, so it can't inherit this trust. (Older repos use repo:OWNER/REPO:...)
command -v gh >/dev/null || { echo "gh (GitHub CLI) is required to look up the repo IDs"; exit 1; }
OWNER_ID=$(gh api "repos/${REPO}" --jq .owner.id)
REPO_ID=$(gh api "repos/${REPO}" --jq .id)
SUB_PREFIX="repo:${REPO%%/*}@${OWNER_ID}/${REPO##*/}@${REPO_ID}"
echo "OIDC subject prefix: ${SUB_PREFIX}"

TRUST=$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Federated": "${OIDC_ARN}" },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": { "${OIDC_URL}:aud": "sts.amazonaws.com" },
      "StringLike":   { "${OIDC_URL}:sub": "${SUB_PREFIX}:*" }
    }
  }]
}
JSON
)

if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  echo "Updating trust policy on $ROLE_NAME"
  aws iam update-assume-role-policy --role-name "$ROLE_NAME" --policy-document "$TRUST"
else
  echo "Creating role $ROLE_NAME"
  aws iam create-role --role-name "$ROLE_NAME" --assume-role-policy-document "$TRUST" \
    --description "GitHub Actions deploy role for ${REPO}" >/dev/null
fi
# Lab simplicity: the pipeline builds IAM, EKS, VPC etc., so it gets admin.
# Production: a scoped policy plus a permissions boundary on everything it creates.
aws iam attach-role-policy --role-name "$ROLE_NAME" --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
ROLE_ARN=$(aws iam get-role --role-name "$ROLE_NAME" --query Role.Arn --output text)

# ---------- 3. backend.hcl for local runs ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cat > "${SCRIPT_DIR}/../terraform/backend.hcl" <<HCL
bucket       = "${STATE_BUCKET}"
key          = "wiz-exercise/terraform.tfstate"
region       = "${REGION}"
use_lockfile = true
encrypt      = true
HCL

CALLER_ARN=$(aws sts get-caller-identity --query Arn --output text)

cat <<DONE

Done. Add these as GitHub repository VARIABLES (Settings > Secrets and variables > Actions > Variables):
  AWS_REGION        = ${REGION}
  AWS_ROLE_ARN      = ${ROLE_ARN}
  TF_STATE_BUCKET   = ${STATE_BUCKET}
  PROJECT           = ${PROJECT}
  SSH_PUBLIC_KEY    = <contents of ~/.ssh/wiz-exercise.pub>
  CLUSTER_ADMIN_ARNS = ["${CALLER_ARN}","${ROLE_ARN}"]

Your current identity is: ${CALLER_ARN}
If it is an assumed-role ARN (arn:aws:sts::...:assumed-role/NAME/session), use the role form
arn:aws:iam::${ACCOUNT_ID}:role/NAME in CLUSTER_ADMIN_ARNS and terraform.tfvars instead.

For local runs, terraform/backend.hcl has been written:
  cd terraform && terraform init -backend-config=backend.hcl
DONE
