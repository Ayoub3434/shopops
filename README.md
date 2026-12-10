# ShopOps - Automated deployment of an e-commerce platform on Amazon EKS (AWS Learner Lab)

University of Constantine 2 - NTIC - DevOps & AWS Cloud. Based on
[aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app).

## Architecture (summary)
GitHub (webhook) -> Jenkins (EC2) -> Docker build -> Trivy scan -> Amazon ECR -> kubectl -> **EKS** (namespace `retail`: ui, catalog, carts, orders, checkout) ->
DynamoDB (carts). Monitoring: Prometheus + Grafana (EBS gp3). Serverless: CloudWatch alarm -> SNS -> Lambda -> DynamoDB + S3.
Everything is created by Terraform and uses the pre-existing **LabRole** (no AWS keys in Git). See `docs/architecture.mmd`.

## Repository layout
| Path                               | Purpose                                                                                                 |
| ---------------------------------- | ------------------------------------------------------------------------------------------------------- |
| `infra/`                           | Terraform: VPC, EKS, node group, add-ons, ECR, DynamoDB, Jenkins EC2, SNS, Lambda, S3, CloudWatch alarm |
| `infra/lambda/incident_handler.py` | Lambda: stores incident in DynamoDB + JSON report in S3                                                 |
| `Jenkinsfile`                      | CI/CD pipeline for the `ui` service                                                                     |
| `k8s/`                             | StorageClass gp3, carts ConfigMap, Jenkins RBAC, HPA, load generator, test pods                         |
| `monitoring/`                      | Helm values for kube-prometheus-stack, PrometheusRule                                                   |
| `ops/`                             | Helper scripts: state bootstrap, deploy, monitoring install, alarm test, **cleanup**, verification      |
| `docs/`                            | Runbook, report template, post-mortem template, defense Q&A, screenshots                                |

## Quick start (each Learner Lab session)
```bash
# 0. Credentials: Learner Lab -> AWS Details -> copy into ~/.aws/credentials (and aws_session_token). NEVER commit.
aws sts get-caller-identity

# 1. Once only
./ops/00-bootstrap-state.sh

# 2. Infrastructure (~15 min)
cd infra && cp terraform.tfvars.example terraform.tfvars   # edit admin_cidr
terraform init -backend-config=backend.hcl
terraform apply
$(terraform output -raw kubeconfig_command) && cd ..

# 3. Application
./ops/10-deploy-retail.sh

# 4. Monitoring
GRAFANA_PASSWORD='choose-one' ./ops/20-install-monitoring.sh

# 5. ALWAYS at the end of the session
./ops/cleanup.sh
```
Full step-by-step guide with screenshots and video clips: **`docs/RUNBOOK.md`**.

## Security notes
No static AWS keys anywhere (LabRole via instance profile / node role). SSH restricted to one IP. Jenkins login required.
Public subnets and node-role credentials are Learner Lab compromises; production would use private subnets + NAT, IRSA / Pod Identity and Secrets Manager.
