#!/usr/bin/env bash
# MANDATORY before closing every Learner Lab session. Order matters: Kubernetes-created AWS resources
# (load balancers, EBS volumes) must be removed BEFORE terraform destroy, otherwise destroy hangs on the VPC.
set -uo pipefail
cd "$(dirname "$0")/.."

echo ">> Deleting every LoadBalancer Service (removes the ELBs)"
kubectl get svc -A --no-headers 2>/dev/null | awk '$3=="LoadBalancer"{print $1" "$2}' | \
  while read -r ns name; do kubectl delete svc "$name" -n "$ns" --wait=false; done

echo ">> Removing monitoring stack and persistent volumes (removes EBS volumes)"
helm uninstall monitoring -n monitoring 2>/dev/null || true
kubectl delete pvc --all -n monitoring --ignore-not-found 2>/dev/null || true
kubectl delete pvc --all -n retail --ignore-not-found 2>/dev/null || true
kubectl delete namespace monitoring retail --ignore-not-found --wait=false 2>/dev/null || true

echo ">> Waiting (max 5 min) for load balancers and PVs to disappear"
for i in $(seq 1 30); do
  ELB=$(aws elb describe-load-balancers --query 'length(LoadBalancerDescriptions)' --output text 2>/dev/null || echo 0)
  PV=$(kubectl get pv --no-headers 2>/dev/null | wc -l)
  echo "   ELBs: $ELB  PVs: $PV"
  [ "$ELB" = "0" ] && [ "$PV" = "0" ] && break
  sleep 10
done

aws s3 rb "s3://shopops-incident-reports-$(aws sts get-caller-identity --query Account --output text)" --force 2>/dev/null || true

echo ">> terraform destroy"
( cd infra && terraform destroy -auto-approve )

echo ">> Verification"
"$(dirname "$0")/verify-clean.sh"
