# ShopOps - Project Report
**Module:** DevOps & AWS Cloud - University of Constantine 2 - NTIC | **Group:** \<names> | **Git repository:** \<URL>

## 1. General description of the project
Goal, context (AWS Academy Learner Lab constraints: LabRole, no NAT, 4 h sessions, $50 budget), the application (AWS retail store, 5 microservices), summary of what was built.

## 2. Global architecture
Insert **your own diagram** (export `docs/architecture.mmd` or redraw in draw.io with only the tools you really used).
Describe the data flow in text: (1) developer push -> (2) webhook -> (3) Jenkins build/scan/push -> (4) ECR -> (5) kubectl rollout on EKS -> (6) customer via load balancer -> (7) carts in DynamoDB -> (8) metrics to Prometheus/Grafana -> (9) CloudWatch alarm -> SNS -> Lambda -> DynamoDB/S3.
Table: tool | role | why chosen | alternative considered.

## 3. Implementation steps (each with commented screenshots)
For every screenshot write: *what it shows* and *what it proves*. Use this skeleton for steps 1-7:
### Step N - <title>
- Objective and design choice (justify)
- Commands / files used
- Screenshot `docs/screenshots/stepN/...` + caption
- Problems met and how they were solved

(Screenshot list per step is in `docs/RUNBOOK.md`.)

## 4. Source code and configuration explained
| File | Role | Main parts to explain |
|---|---|---|
| `infra/versions.tf` | Providers + S3 backend | partial backend config, provider pinning |
| `infra/main.tf` | Provider, LabRole data sources | why `data` and not `resource` for IAM |
| `infra/vpc.tf` | VPC, public subnets, IGW, routes | subnet tags `kubernetes.io/role/elb`, no NAT |
| `infra/eks.tf` | Cluster, launch template, node group, add-ons | LabRole, hop limit 2, STANDARD support, EBS CSI, metrics-server |
| `infra/ecr.tf` | Image repository | scan on push, force_delete |
| `infra/dynamodb.tf` | carts + incidents tables | key schema, GSI `idx_global_customerId`, pay-per-request |
| `infra/jenkins.tf` + `jenkins-userdata.sh.tpl` | Jenkins EC2, SG, EIP, bootstrap | instance profile, IMDSv2, SG rules, swap, tools |
| `infra/serverless.tf` | SNS, Lambda, S3, alarm | permission for SNS->Lambda, alarm dimensions |
| `infra/lambda/incident_handler.py` | Incident handler | parsing, DynamoDB put_item, S3 put_object |
| `Jenkinsfile` | Pipeline | each stage, env vars, Trivy gate, rollback |
| `k8s/*.yaml` | Cluster add-ons and tests | gp3 StorageClass, carts config, RBAC, HPA, load generator |
| `monitoring/values.yaml`, `prometheus-rules.yaml` | Observability | PVC sizing, selectors, PromQL |
| `ops/*.sh` | Automation | bootstrap, deploy, install, test, cleanup, verify |
Paste short key excerpts and explain them line by line.

## 5. Security and FinOps
LabRole only / no keys in Git, SG rules, IMDSv2, RBAC least privilege, Trivy. Cost table (estimated vs actual from the budget counter per session), cleanup proof screenshots.

## 6. Observability comparison: CloudWatch vs Prometheus/Grafana
Level (infrastructure vs pod/app), data model, alerting, cost, retention, when to use each.

## 7. Problems and lessons learned
## 8. Conclusion and improvements for production
Private subnets + NAT, IRSA / Pod Identity, Secrets Manager, HTTPS (ACM/ALB), blocking Trivy gate, GitOps, multi-env.
## Appendix: Git link, post-mortem, link to the demo video
