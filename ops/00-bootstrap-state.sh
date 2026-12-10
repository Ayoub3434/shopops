#!/usr/bin/env bash
# Creates the Terraform remote-state S3 bucket + DynamoDB lock table, then writes infra/backend.hcl.
# Run ONCE. These two resources cost almost nothing and are kept between sessions.
set -euo pipefail
REGION="us-east-1"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
BUCKET="shopops-tfstate-${ACCOUNT}"
TABLE="shopops-tf-lock"

if ! aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
fi
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

if ! aws dynamodb describe-table --table-name "$TABLE" --region "$REGION" >/dev/null 2>&1; then
  aws dynamodb create-table --table-name "$TABLE" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST --region "$REGION"
  aws dynamodb wait table-exists --table-name "$TABLE" --region "$REGION"
fi

cat > "$(dirname "$0")/../infra/backend.hcl" <<HCL
bucket         = "$BUCKET"
key            = "shopops/terraform.tfstate"
region         = "$REGION"
dynamodb_table = "$TABLE"
encrypt        = true
HCL
echo "OK. State bucket: $BUCKET  | lock table: $TABLE"
echo "Next: cd infra && terraform init -backend-config=backend.hcl"
