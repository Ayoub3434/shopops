#requires -Version 5.1
<#
  ShopOps cleanup - PowerShell port of ops/cleanup.sh
  Run BEFORE clicking "End Lab". Order matters: k8s-created AWS resources (ELBs, EBS)
  must be gone before terraform destroy, otherwise destroy hangs on the VPC.
#>

$ErrorActionPreference = "Continue"
$env:AWS_REGION = "us-east-1"   # Learner Lab default; keeps aws calls from failing on "NoRegion"

# --- Preflight -----------------------------------------------------
foreach ($tool in @("aws","kubectl","helm","terraform")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Write-Host "ERROR: '$tool' not found in PATH. Install it first." -ForegroundColor Red
        exit 1
    }
}
$id = aws sts get-caller-identity --query Account --output text 2>$null
if ([string]::IsNullOrWhiteSpace($id)) {
    Write-Host "ERROR: AWS credentials invalid/expired. Copy fresh ones from AWS Details." -ForegroundColor Red
    exit 1
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $RepoRoot
Write-Host "Working dir: $RepoRoot`n" -ForegroundColor DarkGray

# --- 1. Delete LoadBalancer Services --------------------------------
Write-Host ">> Deleting every LoadBalancer Service (removes the ELBs)" -ForegroundColor Cyan
$svcLines = kubectl get svc -A --no-headers 2>$null
if ($svcLines) {
    foreach ($line in $svcLines) {
        $p = $line -split '\s+'
        if ($p.Count -ge 3 -and $p[2] -eq 'LoadBalancer') {
            $ns, $name = $p[0], $p[1]
            Write-Host "   deleting svc/$name -n $ns"
            kubectl delete svc $name -n $ns --wait=false 2>$null | Out-Null
        }
    }
}

# --- 2. Remove monitoring stack and PVs -----------------------------
Write-Host ">> Removing monitoring stack and persistent volumes" -ForegroundColor Cyan
helm uninstall monitoring -n monitoring 2>$null | Out-Null
kubectl delete pvc --all -n monitoring --ignore-not-found 2>$null | Out-Null
kubectl delete pvc --all -n retail     --ignore-not-found 2>$null | Out-Null
kubectl delete namespace monitoring retail --ignore-not-found --wait=false 2>$null | Out-Null

# --- 3. Wait for ELBs and PVs to disappear -------------------------
Write-Host ">> Waiting (max 5 min) for load balancers and PVs to disappear" -ForegroundColor Cyan
for ($i = 1; $i -le 30; $i++) {
    $elbRaw = (aws elb describe-load-balancers --query 'length(LoadBalancerDescriptions)' --output text 2>$null)
    $elb    = if ([string]::IsNullOrWhiteSpace($elbRaw)) { 0 } else { [int]$elbRaw }
    $pvOut  = kubectl get pv --no-headers 2>$null
    $pv     = if ($pvOut) { @($pvOut).Count } else { 0 }
    Write-Host "   ELBs: $elb  PVs: $pv"
    if ($elb -eq 0 -and $pv -eq 0) { break }
    Start-Sleep -Seconds 10
}

# --- 4. terraform destroy ------------------------------------------
Write-Host ">> terraform destroy" -ForegroundColor Cyan
Push-Location (Join-Path $RepoRoot "infra")
try   { terraform destroy -auto-approve }
finally { Pop-Location }

# --- 5. Verification -----------------------------------------------
Write-Host "`n>> Verification" -ForegroundColor Cyan
$verify = Join-Path $PSScriptRoot "verify-clean.ps1"
if (Test-Path $verify) {
    & $verify
} else {
    Write-Host "   (verify-clean.ps1 not found - running inline checks)" -ForegroundColor Yellow
    $checks = @(
        @{ Label = "Classic ELBs";  Cmd = { aws elb   describe-load-balancers --query "length(LoadBalancerDescriptions)" --output text 2>$null } },
        @{ Label = "ALB / NLB";     Cmd = { aws elbv2 describe-load-balancers --query "length(LoadBalancers)"           --output text 2>$null } },
        @{ Label = "EBS volumes";   Cmd = { aws ec2   describe-volumes       --query "length(Volumes)"                  --output text 2>$null } },
        @{ Label = "EC2 instances"; Cmd = { aws ec2   describe-instances     --filters Name=instance-state-name,Values=running,pending,stopped --query "length(Reservations[].Instances[])" --output text 2>$null } },
        @{ Label = "EKS clusters";  Cmd = { aws eks   list-clusters           --query "length(clusters)"                 --output text 2>$null } },
        @{ Label = "NAT gateways";  Cmd = { aws ec2   describe-nat-gateways  --filter Name=state,Values=available,pending  --query "length(NatGateways)" --output text 2>$null } }
    )
    foreach ($c in $checks) {
        $v = & $c.Cmd
        if ([string]::IsNullOrWhiteSpace($v)) { $v = "0" }
        Write-Host ("   {0,-16} {1}" -f $c.Label, $v)
    }
    Write-Host "   -> all counts must be 0" -ForegroundColor Yellow
}
Write-Host "`nDone. Now check the Learner Lab budget counter." -ForegroundColor Green