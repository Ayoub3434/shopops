#requires -Version 5.1
# Deploys the 5 retail-store microservices into 'retail' and adapts them to the lab.
$ErrorActionPreference = "Stop"
$NS = "retail"; $CLUSTER = "eks-shopops"; $REGION = "us-east-1"
$env:AWS_REGION = $REGION

function Check-LastExit { param([string]$What) if ($LASTEXITCODE -ne 0) { throw "$What failed (exit $LASTEXITCODE)" } }

Set-Location (Resolve-Path (Join-Path $PSScriptRoot ".."))

aws eks update-kubeconfig --name $CLUSTER --region $REGION
Check-LastExit "aws eks update-kubeconfig"

$nsExists = kubectl get ns $NS 2>$null
if ([string]::IsNullOrWhiteSpace($nsExists)) {
    kubectl create namespace $NS
    Check-LastExit "kubectl create namespace"
}

New-Item -ItemType Directory -Path "k8s/base" -Force | Out-Null
if (-not (Test-Path "k8s/base/kubernetes.yaml")) {
    Invoke-WebRequest -Uri "https://github.com/aws-containers/retail-store-sample-app/releases/latest/download/kubernetes.yaml" `
        -OutFile "k8s/base/kubernetes.yaml" -UseBasicParsing
    Write-Host ">> Downloaded upstream manifest to k8s/base/kubernetes.yaml (commit it for reproducibility)"
}

kubectl apply -n $NS -f k8s/base/kubernetes.yaml
Check-LastExit "kubectl apply base"
kubectl apply -f k8s/jenkins-rbac.yaml
Check-LastExit "kubectl apply jenkins-rbac"

Write-Host ">> Switching 'carts' to the real DynamoDB table"
kubectl replace -f k8s/carts-configmap.yaml
Check-LastExit "kubectl replace carts-configmap"
kubectl delete deployment carts-dynamodb -n $NS --ignore-not-found
kubectl delete service carts-dynamodb    -n $NS --ignore-not-found
kubectl rollout restart deployment/carts -n $NS
Check-LastExit "kubectl rollout restart carts"

Write-Host ">> ui: LoadBalancer + resources + probes"
kubectl patch svc ui -n $NS -p '{"spec":{"type":"LoadBalancer"}}'
Check-LastExit "kubectl patch svc ui"

# quoted so PowerShell does not split on the commas
kubectl set resources deployment/ui -n $NS '--requests=cpu=200m,memory=256Mi' '--limits=cpu=1,memory=1Gi'
Check-LastExit "kubectl set resources ui"

$probe = kubectl get deploy ui -n $NS -o 'jsonpath={.spec.template.spec.containers[0].livenessProbe}' 2>$null
if ([string]::IsNullOrWhiteSpace($probe)) {
    $patch = @'
[
 {"op":"add","path":"/spec/template/spec/containers/0/livenessProbe","value":{"httpGet":{"path":"/actuator/health/liveness","port":8080},"initialDelaySeconds":45,"periodSeconds":10}},
 {"op":"add","path":"/spec/template/spec/containers/0/readinessProbe","value":{"httpGet":{"path":"/actuator/health/readiness","port":8080},"initialDelaySeconds":20,"periodSeconds":5}}
]
'@
    kubectl patch deployment ui -n $NS --type=json -p $patch
    Check-LastExit "kubectl patch deployment ui"
} else {
    Write-Host "   (probes already defined upstream - left unchanged)"
}

kubectl wait '--for=condition=available' deployment --all -n $NS --timeout=420s
Check-LastExit "kubectl wait"

Write-Host ">> Waiting for the load balancer hostname..."
$HOST = ""
for ($i = 1; $i -le 30; $i++) {
    $HOST = kubectl get svc ui -n $NS -o 'jsonpath={.status.loadBalancer.ingress[0].hostname}' 2>$null
    if ($HOST) { break }
    Start-Sleep -Seconds 10
}
Write-Host "UI URL: http://$HOST   (DNS can take 2-3 minutes to resolve)"
$names = kubectl get deploy ui -n $NS -o 'jsonpath={.spec.template.spec.containers[*].name}'
Write-Host "Container name in ui deployment: $names"