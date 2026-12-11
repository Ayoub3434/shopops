#requires -Version 5.1
# Prints the state of every billable resource type. Screenshot this at the end of each session.
# Expected: everything (none). Only the S3 state bucket and the lock table remain.
$ErrorActionPreference = "Continue"
$R = "us-east-1"
$env:AWS_REGION = $R

function Section {
    param([string]$Title, [scriptblock]$Cmd)
    Write-Host "== $Title ==" -ForegroundColor Cyan
    $out = & $Cmd 2>$null
    $lines = @($out) | Where-Object { $_ -and $_.Trim() -and $_.Trim() -ne "None" }
    if ($lines.Count -eq 0) {
        Write-Host "   (none)"
    } else {
        $lines | ForEach-Object { Write-Host "   $($_.Trim())" }
    }
}

Section "EKS clusters"            { aws eks list-clusters --region $R --output text }
Section "Running EC2 instances"   { aws ec2 describe-instances --region $R --filters Name=instance-state-name,Values=running --query 'Reservations[].Instances[].[InstanceId,InstanceType,Tags[?Key==`Name`]|[0].Value]' --output text }
Section "Classic load balancers"  { aws elb describe-load-balancers --region $R --query 'LoadBalancerDescriptions[].LoadBalancerName' --output text }
Section "ALB/NLB"                 { aws elbv2 describe-load-balancers --region $R --query 'LoadBalancers[].LoadBalancerName' --output text }
Section "Unattached EBS volumes"  { aws ec2 describe-volumes --region $R --filters Name=status,Values=available --query 'Volumes[].VolumeId' --output text }
Section "Elastic IPs"             { aws ec2 describe-addresses --region $R --query 'Addresses[].PublicIp' --output text }
Section "NAT gateways"            { aws ec2 describe-nat-gateways --region $R --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId' --output text }
Section "ShopOps VPCs"            { aws ec2 describe-vpcs --region $R --filters Name=tag:Project,Values=shopops --query 'Vpcs[].VpcId' --output text }
Section "ECR repositories"        { aws ecr describe-repositories --region $R --query 'repositories[].repositoryName' --output text }
Section "Lambda functions"        { aws lambda list-functions --region $R --query 'Functions[].FunctionName' --output text }
Section "DynamoDB tables"         { aws dynamodb list-tables --region $R --output text }
Section "S3 buckets"              { aws s3 ls }

Write-Host "`nExpected after cleanup:" -ForegroundColor Yellow
Write-Host "   - everything (none), EXCEPT:" -ForegroundColor Yellow
Write-Host "   - S3: shopops-tfstate-<account-id>   (state bucket - kept)" -ForegroundColor Yellow
Write-Host "   - DynamoDB: shopops-tf-lock          (lock table - kept)" -ForegroundColor Yellow