# ShopOps Runbook - what to do, when, and what to capture

Legend: 📸 screenshot (save as `docs/screenshots/stepN/<name>.png`) - 🎬 video clip (30-60 s, record with OBS) - 🧠 be able to explain this at the defense.
Screenshot rules: show the terminal prompt or browser URL bar, the date/time when possible, and **never** show credentials, session tokens or the Grafana password.

## 0. Budget plan ($50 Learner Lab)

| Resource (running) | ≈ $/hour |
|---|---|
| EKS control plane | 0.10 |
| 2 x t3.medium nodes | 0.083 |
| Jenkins t3.small + EBS | 0.025 |
| Classic Load Balancer(s) | 0.025-0.05 |
| **Total** | **≈ 0.25-0.30** |

6 sessions x 4 h = 24 h -> **≈ $7-8**. The only real risk is forgetting something running. Rules:
1. Run `ops/cleanup.sh` at the end of **every** session, then screenshot the verification output.
2. After each session check the budget counter in the Learner Lab page (📸 `budget-after-sessionN.png`).
3. Keep `eks_version` in standard support (`aws eks describe-cluster-versions --query 'clusterVersions[].[clusterVersion,status]' --output table`). Extended support costs about 6x more per hour. Verify the value in `infra/variables.tf` (default 1.35) is listed as STANDARD_SUPPORT; change it if not.
4. Learner Lab credentials expire when the session ends: re-copy them into `~/.aws/credentials` each time.

| Session | Content |
|---|---|
| 1 | Steps 1-2 (repo, state, Terraform foundation) |
| 2 | Step 3 (retail store + DynamoDB) and start of step 4 |
| 3 | Step 4 (Jenkins pipeline, webhook, clips) |
| 4 | Step 5 (Prometheus/Grafana) |
| 5 | Step 6 (serverless) |
| 6 | Step 7 (HPA, rollback, post-mortem), final video clips, final cleanup |

Terraform state persists in S3, so each session starts with `terraform apply` (~15 min) and ends with `ops/cleanup.sh`.
Tip: you can combine steps 4-6 into fewer sessions to save time since `terraform apply` already builds Jenkins and the serverless parts.

---
## Step 1 - Initialization & FinOps (~1 h, session 1)

1. On GitHub: fork `aws-containers/retail-store-sample-app`, then **Settings -> rename to `shopops`**. 📸 `step1/github-fork-shopops.png`
2. `git clone https://github.com/<you>/shopops.git && cd shopops`
3. Copy this kit **into the repo root** (folders `infra/ k8s/ monitoring/ ops/ docs/`, file `Jenkinsfile`, `.gitignore` merged, `README.md` replaced). The upstream repo already has its own `terraform/`, `docs/` and `scripts/` folders: that is why the kit uses `infra/` and `ops/`; just merge `docs/`.
4. Start the Learner Lab, open **AWS Details -> AWS CLI -> Show**, paste the 3 values into `~/.aws/credentials`.
5. ```bash
   aws sts get-caller-identity                 # 📸 step1/sts-identity.png
   aws iam get-role --role-name LabRole        # 📸 step1/labrole.png
   aws eks describe-cluster-versions --query 'clusterVersions[].[clusterVersion,status]' --output table   # 📸 step1/eks-versions.png
   ```
6. Budget alert: console -> Billing -> Budgets -> $10 monthly cost budget. Learner Lab may block it: then 📸 the error **and** the lab's budget counter (`step1/budget.png`).
7. `./ops/00-bootstrap-state.sh` -> 📸 `step1/state-bucket.png` (S3 console) and `step1/lock-table.png` (DynamoDB console).
8. `git add . && git commit -m "Add ShopOps kit" && git push`

🧠 Why remote state + lock? Why LabRole instead of access keys? What is FinOps?

## Step 2 - Terraform foundation (~3 h incl. waiting, session 1)

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars && nano terraform.tfvars      # admin_cidr = "$(curl -s ifconfig.me)/32"
terraform init -backend-config=backend.hcl       # 📸 step2/tf-init.png
terraform fmt && terraform validate
terraform plan                                    # 📸 step2/tf-plan-summary.png (the "Plan: N to add" line)
terraform apply                                   # type yes; ~12-15 min. 📸 step2/tf-apply-success.png
$(terraform output -raw kubeconfig_command)
kubectl get nodes -o wide                         # 📸 step2/kubectl-get-nodes.png  (2 Ready nodes)
kubectl get pods -A                               # 📸 step2/pods-kube-system.png (ebs-csi, metrics-server running)
```
Console screenshots: 📸 VPC + subnets + route table (`step2/vpc.png`), EKS cluster *Active* + node group (`step2/eks-cluster.png`), add-ons tab (`step2/eks-addons.png`), ECR repo `retail-ui` (`step2/ecr.png`), DynamoDB tables (`step2/dynamodb-tables.png`), `terraform.tfstate` object in S3 (`step2/state-in-s3.png`).
🎬 **Clip 1 (45 s):** scroll through `infra/*.tf` explaining each file, then `kubectl get nodes`.

🧠 Public subnets vs NAT; what the managed node group and each add-on do; why the launch template has hop limit 2; why `upgrade_policy = STANDARD`.

## Step 3 - Retail store & DynamoDB (~2.5 h, session 2)

```bash
./ops/10-deploy-retail.sh
kubectl get pods -n retail            # 📸 step3/pods-running.png
kubectl get svc -n retail             # 📸 step3/svc-loadbalancer.png (EXTERNAL-IP of ui)
kubectl describe deploy ui -n retail | grep -A6 -E "Liveness|Readiness"   # 📸 step3/probes.png
```
1. Open `http://<EXTERNAL-IP>` (wait 2-3 min for DNS). 📸 `step3/shop-home.png` (URL bar visible).
2. Add a product to the cart. 📸 `step3/cart-with-items.png`.
3. DynamoDB console -> `shopops-carts` -> *Explore items*: the cart record is there. 📸 `step3/dynamodb-cart-item.png`. CLI proof: `aws dynamodb scan --table-name shopops-carts --max-items 3` 📸 `step3/dynamodb-scan.png`.
4. Optional proof the local test DB is gone: `kubectl get deploy -n retail`.

🎬 **Clip 2 (60 s):** browse shop -> add to cart -> show the item in DynamoDB.

If `carts` fails: `kubectl logs deploy/carts -n retail`. See Troubleshooting below.
🧠 Role of each microservice (ui = web front, catalog = products API, carts = shopping cart API, orders = orders API, checkout = orchestrates checkout); hybrid persistence choice; liveness vs readiness.

## Step 4 - Jenkins CI/CD (~3.5 h, sessions 2-3)

Jenkins, Docker, Trivy, kubectl and AWS CLI are already installed by Terraform user-data. Wait ~5 min after `apply`.
```bash
cd infra
terraform output jenkins_url github_webhook_url jenkins_ssh
ssh -i labsuser.pem ubuntu@<IP>            # key from Learner Lab -> AWS Details -> Download PEM (chmod 400)
tail -n 3 /var/log/user-data.log           # must end with BOOTSTRAP DONE
sudo cat /var/lib/jenkins/secrets/initialAdminPassword
docker --version; trivy --version; kubectl version --client; aws sts get-caller-identity   # 📸 step4/tools-on-jenkins.png
```
1. EC2 console -> Jenkins instance -> Security tab shows IAM role **LabRole**. 📸 `step4/jenkins-ec2-role.png`
2. Browser `http://<IP>:8080` -> paste password -> *Install suggested plugins* -> create admin user. 📸 `step4/jenkins-unlock.png`, `step4/jenkins-plugins.png`
3. Manage Jenkins -> Plugins -> install **GitHub** (already included in suggested) and **Pipeline: GitHub Groovy Libraries** is not needed.
4. New Item -> *Pipeline* named `shopops-ui` -> **Build Triggers: GitHub hook trigger for GITScm polling** -> Pipeline from SCM -> Git -> your public repo URL -> branch `*/main` -> Script Path `Jenkinsfile`. 📸 `step4/job-config.png`
5. GitHub repo -> Settings -> Webhooks -> Add: Payload URL = `github_webhook_url` output, content type `application/json`, event *push*. After a push, the delivery must show a green tick. 📸 `step4/github-webhook.png`
6. Make the Jenkins RBAC effective (already applied by step 3). Then click **Build Now** once. First build: ~8-12 min (Java build on t3.small). Fix any error with Troubleshooting below.
7. 📸 `step4/pipeline-stage-view.png` (all green), `step4/trivy-report.png` (console excerpt), `step4/ecr-image-tag.png` (ECR image tagged with build number), `step4/kubectl-rollout.png`.
8. **Visible change:** find the UI text, e.g. `grep -rn "Retail Store" src/ui/src/main/resources/templates | head`, edit it (a banner or footer text), commit, push. The pipeline starts alone. 📸 `step4/ui-before.png` and `step4/ui-after.png`.
9. Optional gate demo: Build with parameters -> `FAIL_ON_CRITICAL=true`; show the pipeline stop at Trivy if CRITICAL findings exist. 📸 `step4/trivy-gate.png`

🎬 **Clip 3 (90 s, the key demo):** `git push` -> Jenkins starts by itself -> stages go green -> refresh the shop -> new text.
🧠 Stage order (scan before push, push before deploy), why unique tags, how Jenkins authenticates (instance profile, then Kubernetes RBAC for `system:nodes`), why the Elastic IP, `post { failure }` auto-rollback.

## Step 5 - Prometheus & Grafana (~3 h, session 4)

```bash
GRAFANA_PASSWORD='<choose>' ./ops/20-install-monitoring.sh
kubectl get pvc -n monitoring                    # 📸 step5/pvc-bound.png
kubectl get pods -n monitoring                   # 📸 step5/monitoring-pods.png
kubectl get storageclass                         # 📸 step5/storageclass-gp3.png
```
EC2 console -> Volumes: gp3 volumes created by the CSI driver. 📸 `step5/ebs-volumes.png`
```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80          # terminal 1
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090   # terminal 2
```
1. Grafana `http://localhost:3000` -> Dashboards -> *Kubernetes / Compute Resources / Namespace (Pods)* -> namespace `retail`. 📸 `step5/grafana-dashboard.png`
2. Dashboard -> Share/Export -> *Export as JSON* -> save in `monitoring/dashboards/k8s-namespace-pods.json` and commit it (deliverable).
3. Prometheus -> Status -> Targets. 📸 `step5/prometheus-targets.png`; Alerts page shows `PodCrashLoopBackOff` inactive. 📸 `step5/rule-loaded.png`
4. Trigger: `kubectl apply -f k8s/crashloop-test.yaml` -> wait ~3 min -> Prometheus Alerts: Pending then **Firing**. 📸 `step5/alert-pending.png`, `step5/alert-firing.png`; Alertmanager `:9093`. 📸 `step5/alertmanager.png`
5. Persistence proof: `kubectl delete pod -n monitoring prometheus-monitoring-kube-prometheus-prometheus-0` -> pod returns and old graph data remains. 📸 `step5/persistence.png`
6. `kubectl delete -f k8s/crashloop-test.yaml`

🎬 **Clip 4 (60 s):** Grafana dashboard with live data -> apply crash pod -> alert fires.
🧠 Scrape model, ServiceMonitor, PromQL of the rule, Alertmanager's role, why PVC, why port-forward instead of a LoadBalancer, what is disabled and why (etcd/scheduler on EKS).

## Step 6 - CloudWatch & serverless (~3 h, session 5)

Everything was created by Terraform (SNS, Lambda, S3, alarm). Verify, then test:
1. Console screenshots: alarm `shopops-eks-node-cpu-high` OK state (`step6/alarm-ok.png`), SNS topic + Lambda subscription (`step6/sns-subscription.png`), Lambda code + env vars (`step6/lambda-config.png`).
2. `./ops/30-test-alarm.sh` -> 📸 `step6/test-script-output.png`
3. Alarm history in OK -> ALARM -> (later) OK. 📸 `step6/alarm-in-alarm.png`
4. Lambda logs (Monitor -> View CloudWatch logs). 📸 `step6/lambda-logs.png`
5. DynamoDB `shopops-incidents` items. 📸 `step6/incidents-table.png`; S3 report JSON opened. 📸 `step6/s3-report.png`
6. Optional real trigger: `kubectl apply -f k8s/cpu-stress.yaml` (CPU shows after 5-10 min), then delete it.
7. Write the **comparison paragraph** (CloudWatch vs Prometheus) in the report.

🎬 **Clip 5 (60 s):** `ops/30-test-alarm.sh` -> show item in DynamoDB -> show JSON in S3.
🧠 Event-driven design, why serverless, SNS permission to invoke Lambda, why `str()` for numbers in DynamoDB, LabRole as execution role.

## Step 7 - HPA, rollout/rollback, post-mortem, cleanup (~2 h, session 6)

```bash
kubectl top nodes && kubectl top pods -n retail            # metrics-server works. 📸 step7/kubectl-top.png
kubectl apply -f k8s/hpa-ui.yaml
kubectl get hpa -n retail -w                                # terminal 1  (📸 step7/hpa-before.png)
kubectl apply -f k8s/load-generator.yaml                    # terminal 2
kubectl get pods -n retail -w                               # 📸 step7/hpa-scaling.png (2 -> up to 5 replicas)
kubectl delete -f k8s/load-generator.yaml                   # replicas drop back after ~1-5 min (📸 step7/hpa-scaledown.png)
```
If new `ui` pods stay Pending ("Too many pods"): re-run Terraform with `-var node_desired=3`.

Rolling update + rollback:
```bash
kubectl rollout history deployment/ui -n retail                          # 📸 step7/rollout-history.png
kubectl set image deployment/ui "*=nginx:does-not-exist" -n retail       # simulate a bad release
kubectl rollout status deployment/ui -n retail --timeout=60s || true
kubectl get pods -n retail                                               # ImagePullBackOff, old pods still serving. 📸 step7/bad-rollout.png
kubectl rollout undo deployment/ui -n retail                             # 📸 step7/rollback.png
kubectl rollout status deployment/ui -n retail
```
(Note: do the bad-image test **after** the HPA part; the next Jenkins build also resets the image.)

Post-mortem: fill `docs/postmortem-template.md` (rename `docs/postmortem.md`, 1 page) using this bad rollout or the CPU alarm as the incident.

Final cleanup (mandatory):
```bash
./ops/cleanup.sh        # 📸 step7/cleanup-destroy.png and step7/verify-clean.png (all sections empty)
```
Also 📸 the Learner Lab budget counter (`step7/final-budget.png`) and Cost Explorer if available.
🎬 **Clip 6 (60 s):** HPA scaling under load, bad rollout + rollback, cleanup verification.

---
## Final video (5-8 min) - assemble from the clips and narrate the *why*
| Time | Content (clip) |
|---|---|
| 0:00-1:00 | Architecture diagram + data flow, tools and their role |
| 1:00-2:00 | Terraform walkthrough and resulting AWS resources (clip 1) |
| 2:00-3:30 | Live CI/CD push -> deploy (clip 3) |
| 3:30-4:30 | Store + cart in DynamoDB (clip 2) |
| 4:30-5:30 | Grafana + alert (clip 4) |
| 5:30-6:30 | CloudWatch -> SNS -> Lambda -> DynamoDB/S3 (clip 5) |
| 6:30-7:30 | HPA, rollback, cleanup proof (clip 6) |

## Troubleshooting
| Symptom | Fix |
|---|---|
| `terraform apply`: cannot find LabInstanceProfile / LabRole | Lab not started or wrong account; re-check `aws sts get-caller-identity` |
| EKS version not supported / `upgrade_policy` error | Use a version listed by `describe-cluster-versions`; update provider with `terraform init -upgrade` |
| Node group `CREATE_FAILED` / nodes not joining | Check subnets have route to IGW and `map_public_ip_on_launch`; look at the node group health issues in the console |
| Pods Pending, "Too many pods" | t3.medium = 17 pods; `terraform apply -var node_desired=3` |
| `carts` CrashLoop, AccessDenied or credentials error | Launch template hop limit must be 2 (replace nodes if you changed it). Check `kubectl exec deploy/carts -n retail -- env | grep RETAIL_CART`. Table schema must include GSI `idx_global_customerId` |
| EBS PVC stays Pending | `kubectl get pods -n kube-system | grep ebs`; `kubectl logs -n kube-system deploy/ebs-csi-controller -c ebs-plugin` (credentials/hop-limit issues) |
| Jenkins: `permission denied` on docker.sock | `sudo usermod -aG docker jenkins && sudo systemctl restart jenkins` |
| Jenkins: kubectl `Forbidden` / `You must be logged in` | `kubectl apply -f k8s/jenkins-rbac.yaml`; check `aws sts get-caller-identity` on the Jenkins host shows LabRole. If `You must be logged in`, add an EKS access entry for LabRole (console -> cluster -> Access) |
| Jenkins build killed / OOM | Check swap (`free -m`); retry; as last resort `instance_type = "t3.medium"` in `jenkins.tf` |
| Webhook delivery fails | Elastic IP in URL? port 8080 open? URL ends with `/github-webhook/` |
| `terraform destroy` stuck on VPC/subnets | Leftover ELB or ENI: delete LoadBalancer services, wait, delete leftover load balancers/volumes in the console, re-run destroy |
| Credentials expired | Re-copy from Learner Lab AWS Details |
