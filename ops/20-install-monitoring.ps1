#requires -Version 5.1
# Installs kube-prometheus-stack with EBS gp3 persistence.
# Usage: $env:GRAFANA_PASSWORD='choose-one'; .\ops\20-install-monitoring.ps1
$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($env:GRAFANA_PASSWORD)) {
    throw 'Set $env:GRAFANA_PASSWORD first (it is never stored in Git). Example: $env:GRAFANA_PASSWORD="MyPass123"'
}

function Check-LastExit { param([string]$What) if ($LASTEXITCODE -ne 0) { throw "$What failed (exit $LASTEXITCODE)" } }
Set-Location (Resolve-Path (Join-Path $PSScriptRoot ".."))

# idempotent namespace creation
$nsExists = kubectl get ns monitoring 2>$null
if ([string]::IsNullOrWhiteSpace($nsExists)) {
    kubectl create namespace monitoring
    Check-LastExit "kubectl create namespace monitoring"
}

kubectl apply -f k8s/storageclass-gp3.yaml
Check-LastExit "kubectl apply storageclass-gp3"

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>$null
helm repo update
Check-LastExit "helm repo update"

helm upgrade --install monitoring prometheus-community/kube-prometheus-stack `
    -n monitoring -f monitoring/values.yaml `
    --set "grafana.adminPassword=$env:GRAFANA_PASSWORD" `
    --wait --timeout 10m
Check-LastExit "helm upgrade --install"

kubectl apply -f monitoring/prometheus-rules.yaml
Check-LastExit "kubectl apply prometheus-rules"

kubectl get pvc -n monitoring

Write-Host @"

Grafana   : kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80      -> http://localhost:3000 (admin / your password)
Prometheus: kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
Alertmgr  : kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093
"@