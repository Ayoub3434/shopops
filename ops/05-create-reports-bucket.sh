#!/usr/bin/env bash
# Creates the incident-report bucket outside Terraform (Learner Lab SCP blocks GetObjectLockConfiguration).
set -euo pipefail
REGION="us-east-1"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
BUCKET="shopops-incident-reports-${ACCOUNT}"

if ! aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
fi
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "OK: $BUCKET"