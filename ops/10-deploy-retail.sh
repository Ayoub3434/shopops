#!/usr/bin/env bash
# Deploys the 5 retail-store microservices into namespace 'retail' and adapts them to the lab:
#  - cart -> real DynamoDB table (shopops-carts) using the node role (LabRole)
#  - ui   -> Service type LoadBalancer, CPU/memory requests (needed by the HPA), probes
#  - Jenkins RBAC (so the pipeline can update the ui deployment)
set -euo pipefail
cd "$(dirname "$0")/.."
NS=retail; CLUSTER=eks-shopops; REGION=us-east-1

aws eks update-kubeconfig --name "$CLUSTER" --region "$REGION"
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create namespace "$NS"

mkdir -p k8s/base
if [ ! -f k8s/base/kubernetes.yaml ]; then
  curl -fsSL -o k8s/base/kubernetes.yaml \
    https://github.com/aws-containers/retail-store-sample-app/releases/latest/download/kubernetes.yaml
  echo ">> Downloaded upstream manifest to k8s/base/kubernetes.yaml (commit it for reproducibility)"
fi

kubectl apply -n "$NS" -f k8s/base/kubernetes.yaml
kubectl apply -f k8s/jenkins-rbac.yaml

echo ">> Switching 'carts' to the real DynamoDB table"
kubectl replace -f k8s/carts-configmap.yaml
kubectl delete deployment carts-dynamodb -n "$NS" --ignore-not-found   # local test DB no longer needed
kubectl delete service carts-dynamodb -n "$NS" --ignore-not-found
kubectl rollout restart deployment/carts -n "$NS"

echo ">> ui: LoadBalancer + resources + probes"
kubectl patch svc ui -n "$NS" -p '{"spec":{"type":"LoadBalancer"}}'
kubectl set resources deployment/ui -n "$NS" --requests=cpu=200m,memory=256Mi --limits=cpu=1,memory=1Gi
if [ -z "$(kubectl get deploy ui -n "$NS" -o jsonpath='{.spec.template.spec.containers[0].livenessProbe}')" ]; then
  kubectl patch deployment ui -n "$NS" --type=json -p '[
   {"op":"add","path":"/spec/template/spec/containers/0/livenessProbe","value":{"httpGet":{"path":"/actuator/health/liveness","port":8080},"initialDelaySeconds":45,"periodSeconds":10}},
   {"op":"add","path":"/spec/template/spec/containers/0/readinessProbe","value":{"httpGet":{"path":"/actuator/health/readiness","port":8080},"initialDelaySeconds":20,"periodSeconds":5}}]'
else
  echo "   (probes already defined upstream - left unchanged)"
fi

kubectl wait --for=condition=available deployment --all -n "$NS" --timeout=420s
echo ">> Waiting for the load balancer hostname..."
for i in $(seq 1 30); do
  HOST=$(kubectl get svc ui -n "$NS" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
  [ -n "$HOST" ] && break; sleep 10
done
echo "UI URL: http://$HOST   (DNS can take 2-3 minutes to resolve)"
echo "Container name in ui deployment: $(kubectl get deploy ui -n $NS -o jsonpath='{.spec.template.spec.containers[*].name}')"
