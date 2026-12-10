#!/usr/bin/env bash
# Installs Prometheus + Grafana + Alertmanager (kube-prometheus-stack) with EBS gp3 persistence.
# Usage: GRAFANA_PASSWORD='choose-one' ./ops/20-install-monitoring.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GRAFANA_PASSWORD:?Set GRAFANA_PASSWORD first (it is never stored in Git)}"

kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f k8s/storageclass-gp3.yaml

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring -f monitoring/values.yaml \
  --set grafana.adminPassword="$GRAFANA_PASSWORD" \
  --wait --timeout 10m

kubectl apply -f monitoring/prometheus-rules.yaml
kubectl get pvc -n monitoring
cat <<MSG

Grafana   : kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80      -> http://localhost:3000 (admin / your password)
Prometheus: kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
Alertmgr  : kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093
MSG
