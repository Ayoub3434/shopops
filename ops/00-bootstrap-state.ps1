#requires -Version 5.1
# Creates the Terraform remote-state S3 bucket + DynamoDB lock table, then writes infra/backend.hcl.
# Run ONCE. These two resources cost almost nothing and are kept between sessions.
$ErrorActionPreference = "Stop"
$REGION = "us-east-1"
$env:AWS_REGION = $REGION

function Check-LastExit { param([string]$What) if ($LASTEXITCODE -ne 0) { throw "$What failed (exit $LASTEXITCODE)" } }

# --- Resolve account + names ---------------------------------------
$ACCOUNT = (aws sts get-caller-identity --query Account --output text 2>$null)
Check-LastExit "aws sts get-caller-identity"
$ACCOUNT = $ACCOUNT.Trim()
if ($ACCOUNT -notmatch '^\d{12}$') { throw "Unexpected account id: '$ACCOUNT'. Are your Learner Lab credentials valid?" }

$BUCKET = "shopops-tfstate-$ACCOUNT"
$TABLE  = "shopops-tf-lock"
Write-Host "Account : $ACCOUNT"
Write-Host "Bucket  : $BUCKET"
Write-Host "Table   : $TABLE`n"

# --- S3 bucket (create only if missing) ----------------------------
aws s3api head-bucket --bucket $BUCKET 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host ">> Creating S3 bucket $BUCKET"
    aws s3api create-bucket --bucket $BUCKET --region $REGION
    Check-LastExit "aws s3api create-bucket"
} else {
    Write-Host ">> S3 bucket already exists - reusing"
}

Write-Host ">> Enabling versioning, SSE-S3 encryption, public-access block"
aws s3api put-bucket-versioning --bucket $BUCKET --versioning-configuration Status=Enabled
Check-LastExit "put-bucket-versioning"

aws s3api put-bucket-encryption --bucket $BUCKET `
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
Check-LastExit "put-bucket-encryption"

aws s3api put-public-access-block --bucket $BUCKET `
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
Check-LastExit "put-public-access-block"

# --- DynamoDB lock table (create only if missing) ------------------
aws dynamodb describe-table --table-name $TABLE --region $REGION 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host ">> Creating DynamoDB table $TABLE"
    aws dynamodb create-table --table-name $TABLE `
        --attribute-definitions AttributeName=LockID,AttributeType=S `
        --key-schema AttributeName=LockID,KeyType=HASH `
        --billing-mode PAY_PER_REQUEST --region $REGION
    Check-LastExit "dynamodb create-table"

    Write-Host ">> Waiting for table to become ACTIVE..."
    aws dynamodb wait table-exists --table-name $TABLE --region $REGION
    Check-LastExit "dynamodb wait table-exists"
} else {
    Write-Host ">> DynamoDB table already exists - reusing"
}

# --- Write infra/backend.hcl ---------------------------------------
$InfraDir = Resolve-Path (Join-Path $PSScriptRoot "..\infra")
$BackendFile = Join-Path $InfraDir "backend.hcl"

$content = @"
bucket         = "$BUCKET"
key            = "shopops/terraform.tfstate"
region         = "$REGION"
dynamodb_table = "$TABLE"
encrypt        = true
"@

# ASCII + no BOM -> Terraform parses it on any OS
Set-Content -Path $BackendFile -Value $content -Encoding ascii -NoNewline

Write-Host "`nOK. State bucket: $BUCKET  | lock table: $TABLE" -ForegroundColor Green
Write-Host "backend.hcl written to: $BackendFile" -ForegroundColor Green
Write-Host "Next: cd infra; terraform init -backend-config backend.hcl" -ForegroundColor Yellow