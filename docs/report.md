# ShopOps - Project Report
**Module:** DevOps & AWS Cloud - University of Constantine 2 - NTIC | **Group:** Behnas Ayoub | **Git repository:** https://github.com/Ayoub3434/shopops

## 1. General description of the project
ShopOps automates the deployment of the AWS Retail Store sample application (five microservices: ui, catalog, cart, orders, checkout) on Amazon EKS, using AWS Academy Learner Lab constraints: a single pre-created role (LabRole) for all services, no NAT Gateway (public subnets only), sessions of about 4 hours, and a $50 budget.

The project covers six layers: infrastructure as code (Terraform), a CI/CD pipeline (Jenkins, Docker, Trivy, ECR, kubectl), Kubernetes orchestration with autoscaling and rollback, observability (Prometheus and Grafana), serverless remediation (CloudWatch, SNS, Lambda, DynamoDB, S3), and FinOps cleanup.

## 2. Global architecture
The project brief defines the target architecture below. The deployed system follows it with the changes listed after the figure.

![Target architecture from the project brief](architecture-target.png)

**As-built architecture.** This diagram shows the system as it was deployed in the lab. The differences from the target design are that the cluster is reached through a classic load balancer created by the `ui` LoadBalancer service (no ALB), the catalog, orders, and checkout data stores run inside the cluster (no RDS), and the S3 archive is blocked by the lab policy.

```mermaid
flowchart LR
  Dev([Developer]) -->|git push| GH["GitHub fork: shopops"]
  GH -->|webhook :8080| J
  subgraph AWS["AWS Cloud, us-east-1, managed by Terraform"]
    subgraph VPC["VPC 10.0.0.0/16, 2 public subnets"]
      J["Jenkins EC2 t3.small<br/>Docker, Trivy, kubectl, AWS CLI<br/>LabRole"]
      ELB["Classic load balancer"]
      subgraph EKS["EKS eks-shopops, 2 x t3.medium"]
        UI["ui"] --> CAT["catalog + MySQL"]
        UI --> CART["carts"]
        UI --> ORD["orders + PostgreSQL + RabbitMQ"]
        UI --> CHK["checkout + Redis"]
        MON["Prometheus, Grafana, Alertmanager"]
      end
    end
    ECR["ECR retail-ui"]
    DDB[("DynamoDB: shopops-carts, shopops-incidents")]
    CW["CloudWatch alarm: node CPU"]
    SNS["SNS topic shopops-alerts"]
    LMB["Lambda shopops-incident-handler"]
    S3[("S3 incident reports, blocked in lab")]
  end
  J -->|build, scan, push| ECR
  J -->|kubectl set image| EKS
  ECR -.->|image pull| UI
  Customer([Customer]) --> ELB --> UI
  CART --> DDB
  MON -.->|scrapes metrics| EKS
  CW --> SNS --> LMB --> DDB
  LMB -.-> S3
```


Data flow: (1) developer pushes to GitHub, (2) the webhook starts Jenkins, (3) Jenkins builds, scans with Trivy, and pushes the image to ECR, (4) Jenkins updates the `ui` deployment on EKS and waits for rollout, (5) customers reach the store through the load balancer, (6) carts are stored in DynamoDB, (7) Prometheus and Grafana collect metrics from the cluster, (8) a CloudWatch alarm on node CPU publishes to SNS, which invokes a Lambda that writes the incident to DynamoDB and a JSON report to S3.

| Tool | Role | Why chosen | Alternative considered |
|---|---|---|---|
| Terraform | Creates VPC, EKS, ECR, DynamoDB, Jenkins, SNS, Lambda | Repeatable, reviewable, and destroyable with one command | CloudFormation, eksctl |
| GitHub + webhook | Source and push trigger | Standard workflow, instant trigger | Jenkins polling |
| Jenkins | CI/CD pipeline | Required by the module; runs on one EC2 instance | GitHub Actions, CodeBuild |
| Docker + Trivy | Build image, scan for vulnerabilities | Free, standard, runs in the pipeline | Snyk, ECR scan only |
| Amazon ECR | Image registry | Native to AWS, works with LabRole | Docker Hub |
| Amazon EKS | Kubernetes cluster | Managed control plane | Self-managed Kubernetes on EC2 |
| Helm (kube-prometheus-stack) | Prometheus, Grafana, Alertmanager | One chart for the full stack | Manual manifests |
| CloudWatch, SNS, Lambda | Infrastructure alarm and serverless remediation | Event-driven, no servers to run | Always-on worker |
| DynamoDB | Carts and incident records | Managed, pay-per-request, fits key-value access | RDS (more cost) |

## 3. Implementation steps (each with commented screenshots)
Each step lists its objective, design choices, commands and files, the screenshots with what each one shows, and the problems met.

### Step 1 - Initialization and FinOps
- Objective: fork and rename the reference repository, confirm the lab role, check the EKS version support, set a budget alert, and create remote Terraform state with a lock table.
- Design choices:
  - **EKS 1.35 instead of 1.30.** The brief asks for 1.30, but 1.30 is not in the version list returned for this region (the oldest listed is 1.32). We used 1.35, which is in standard support. Extended support costs about six times more per hour, so we avoided it.
  - **LabRole for the cluster, nodes, Jenkins, and Lambda.** The Learner Lab does not allow creating IAM roles, so one existing role is reused. No access keys are stored in Git.
  - **Remote state with a lock table.** The state lives in S3 with versioning, and DynamoDB prevents two applies from running at once. The state survives `terraform destroy`, so the next session starts from the same state.
- Commands / files: GitHub fork and rename; `aws sts get-caller-identity`; `aws iam get-role --role-name LabRole`; `aws eks describe-cluster-versions`; `ops/00-bootstrap-state.sh`.
- Screenshots:
  - **github-fork-shopops.png**: the repository `shopops` is public and marked "forked from aws-containers/retail-store-sample-app", with one commit ahead of upstream (the kit). Proves the fork exists under the required name.

      ![step1 github-fork-shopops.png](screenshots/step1/github-fork-shopops.png)

  - **sts-identity.png**: `aws sts get-caller-identity` returns the account and the Learner Lab assumed-role session. Proves the CLI works with temporary lab credentials.

      ![step1 sts-identity.png](screenshots/step1/sts-identity.png)

  - **labrole.png**: `aws iam get-role --role-name LabRole` shows the role ARN and its trust policy, which allows EKS, Lambda, DynamoDB, and other services to assume it. Proves the role used everywhere in the project exists.

      ![step1 labrole.png](screenshots/step1/labrole.png)

  - **eks-versions.png**: the version table shows 1.37, 1.36, and 1.35 as STANDARD_SUPPORT and 1.34 and older as EXTENDED_SUPPORT. Proves 1.35 is the right choice for a low-cost lab.

      ![step1 eks-versions.png](screenshots/step1/eks-versions.png)

  - **budget.png**: AWS Budgets shows "my budget" at $10.00 with status Healthy. Proves the spending alert is active.

      ![step1 budget.png](screenshots/step1/budget.png)

  - **state-bucket.png**: S3 bucket the state bucket `shopops-tfstate-851725566824` with Bucket Versioning Enabled. Proves Terraform state is versioned and recoverable.

      ![step1 state-bucket.png](screenshots/step1/state-bucket.png)

  - **lock-table.png**: DynamoDB table `shopops-tf-lock` with partition key LockID, status Active. Proves state locking is available.

      ![step1 lock-table.png](screenshots/step1/lock-table.png)

- Problems and solutions:
  - The brief's EKS version (1.30) was unavailable, so we used 1.35 and documented the change.

### Step 2 - Terraform foundation (VPC, EKS, ECR, DynamoDB, Jenkins)
- Objective: build the whole AWS foundation from code, with no NAT Gateway, using LabRole for the cluster and nodes.
- Design choices:
  - **Public subnets only** in two Availability Zones (us-east-1a and us-east-1b). A NAT Gateway costs about $35 a month, which the lab budget can't absorb.
  - **Managed node group** of two `t3.medium` instances. AWS handles node upgrades and replacement, and the nodes use LabRole.
  - **EKS 1.35** in standard support, with the EBS CSI driver (for the gp3 volumes in Step 5) and metrics-server (for the HPA in Step 7) installed as managed add-ons.
  - **DynamoDB** with pay-per-request billing for `shopops-carts` and `shopops-incidents`, so the lab pays only for what it uses.
  - **Terraform state** in S3 with the lock table from Step 1, kept outside `terraform destroy` so it survives cleanup.
- Commands / files: `infra/*.tf` (vpc, eks, ecr, dynamodb, jenkins, serverless), `terraform init -backend-config=backend.hcl`, `terraform plan`, `terraform apply`, `kubectl get nodes -o wide`, `kubectl get pods -A`.
- Terraform result: `Plan: 23 to add, 0 to change, 0 to destroy`, then `Apply complete! Resources: 23 added, 0 changed, 0 destroyed`. The outputs include the ECR URL, the DynamoDB table names, the Jenkins IP and webhook URL, and the SNS topic ARN.
- Screenshots:
  - **tf-init.png**: `terraform init -backend-config=backend.hcl` configures the S3 backend and installs the AWS provider (v6.75.0) and the archive provider. Proves Terraform reaches the remote state. The output also warns that `dynamodb_table` is deprecated in favor of `use_lockfile`, which we accepted for this project.

      ![step2 tf-init.png](screenshots/step2/tf-init.png)

  - **tf-plan-summary.png**: `Plan: 23 to add, 0 to change, 0 to destroy`. Proves the plan creates the whole foundation and changes nothing else.

      ![step2 tf-plan-summary.png](screenshots/step2/tf-plan-summary.png)

  - **tf-apply-success.png**: `Apply complete! Resources: 23 added` and the outputs (alarm name, tables, ECR URL, Jenkins IP, webhook URL, SNS ARN, reports bucket). Proves the apply finished and records every endpoint the later steps use.

      ![step2 tf-apply-success.png](screenshots/step2/tf-apply-success.png)

  - **vpc.png**: `shopops-vpc` (10.0.0.0/16), two public subnets (us-east-1a and us-east-1b), route table `shopops-public-rt`, and internet gateway `shopops-igw`. Proves the network matches the design, with no NAT Gateway.

      ![step2 vpc.png](screenshots/step2/vpc.png)

  - **eks-cluster.png**: cluster `eks-shopops` Active, Kubernetes 1.35, standard support until March 27, 2027, LabRole as the cluster role, 0 health issues. Proves the control plane is healthy and in standard support.

      ![step2 eks-cluster.png](screenshots/step2/eks-cluster.png)

  - **eks-nodegroup.png**: node group `shopops-workers` with two `t3.medium` On-Demand nodes, both Ready. Proves the managed node group joined the cluster.

      ![step2 eks-nodegroup.png](screenshots/step2/eks-nodegroup.png)

  - **eks-addons.png**: Amazon EBS CSI Driver v1.69.0 and Metrics Server v0.9.1, both Active. Proves the storage and metrics add-ons that Steps 5 and 7 depend on.

      ![step2 eks-addons.png](screenshots/step2/eks-addons.png)

  - **ecr.png**: repository `retail-ui` with scan on push, AES-256 encryption, and mutable tags. Proves the image registry exists for the pipeline.

      ![step2 ecr.png](screenshots/step2/ecr.png)

  - **dynamodb-tables.png**: `shopops-carts` (one index), `shopops-incidents`, and `shopops-tf-lock`, all Active and on-demand. Proves the data stores for the app and the Lambda exist.

      ![step2 dynamodb-tables.png](screenshots/step2/dynamodb-tables.png)

  - **state-in-s3.png**: `terraform.tfstate` (74.9 KB) under `shopops/` in the state bucket. Proves the state is stored remotely, not on the laptop.

      ![step2 state-in-s3.png](screenshots/step2/state-in-s3.png)

  - **kubectl-get-nodes.png**: two nodes Ready, Kubernetes v1.35.11, Amazon Linux 2023, container runtime containerd. Proves the kubeconfig works and the nodes are healthy.

      ![step2 kubectl-get-nodes.png](screenshots/step2/kubectl-get-nodes.png)

  - **pods-kube-system.png**: aws-node, coredns, ebs-csi controller and node, kube-proxy, and metrics-server pods all Running with 0 restarts. Proves the cluster's system components are healthy before the app is deployed.

      ![step2 pods-kube-system.png](screenshots/step2/pods-kube-system.png)

- Problems and solutions:
  - Terraform reports deprecated arguments (`hash_key` on DynamoDB and `dynamodb_table` on the backend). They still work, so we kept them and noted them as follow-up items for the next Terraform version.
  - The brief specifies EKS 1.30, which is not offered. We used 1.35 (see Step 1).

### Step 3 - Retail store and DynamoDB cart
- Objective: deploy the five AWS Retail Store microservices to the `retail` namespace, expose the storefront through a public load balancer, and store the shopping cart in DynamoDB instead of an in-cluster database.
- Design choices:
  - **In-cluster MySQL, PostgreSQL, RabbitMQ, and Redis** for catalog, orders, and checkout. This is the "minimal" mode of the reference repository, which saves the cost of RDS and ElastiCache in the lab.
  - **DynamoDB for the cart.** The `carts` service writes to `shopops-carts`, so cart data is managed by AWS and survives pod restarts. The item key is `customerId:itemId`.
  - **Service type LoadBalancer on `ui` only.** The storefront is the only public entry point. The other services stay internal (ClusterIP).
  - **Liveness and readiness probes** on the `ui` deployment. Readiness controls when a pod receives traffic, and liveness restarts a stuck pod. The ConfigMap supplies the settings.
- Commands / files: `ops/10-deploy-retail.sh`, `k8s/` manifests, `kubectl get pods -n retail`, `kubectl get svc -n retail`, `kubectl describe deploy ui -n retail`, `aws dynamodb scan`.
- Screenshots:
  - **pods-running.png**: all retail pods are 1/1 Running (carts, catalog, catalog-mysql, checkout, checkout-redis, orders, orders-postgresql, orders-rabbitmq, and ui). Proves the full application is up. `catalog` shows 2 restarts from its first minute, while its database was still starting, and then stayed stable.

      ![step3 pods-running.png](screenshots/step3/pods-running.png)

  - **svc-loadbalancer.png**: the `ui` service is type LoadBalancer on port 80 with a public Elastic Load Balancer hostname, and the other services are ClusterIP. Proves that only the storefront is exposed to the internet.

      ![step3 svc-loadbalancer.png](screenshots/step3/svc-loadbalancer.png)

  - **probes.png**: the `ui` deployment has liveness on `/actuator/health/liveness` (delay 45 s, period 10 s) and readiness on `/actuator/health/readiness` (delay 20 s, period 5 s), with 3 failures allowed. Proves the probes are configured for graceful startup and self-healing.

      ![step3 probes.png](screenshots/step3/probes.png)

  - **shop-home.png**: the Demo Store home page served through the load balancer's address, with an empty cart. Proves end-to-end traffic from the internet to the `ui` pod.

      ![step3 shop-home.png](screenshots/step3/shop-home.png)

  - **cart-with-items.png**: the Loadout page with one item (Aqua Ace GT, quantity 1, $10000) and the cart badge at 1. Proves the `ui` pod calls the `carts` service, which writes to DynamoDB.

      ![step3 cart-with-items.png](screenshots/step3/cart-with-items.png)

  - **dynamodb-cart-item.png**: the DynamoDB console Explore items view of `shopops-carts`, returning the same item with `customerId`, `itemId`, `quantity` 1, and `unitPrice` 10000. Proves the cart data is in DynamoDB, not in the cluster.

      ![step3 dynamodb-cart-item.png](screenshots/step3/dynamodb-cart-item.png)

  - **dynamodb-scan.png**: `aws dynamodb scan --table-name shopops-carts --max-items 3` returns the item from the CLI, with `unitPrice` stored as a number (`N`). Proves the same data is reachable from the command line, not only the console.

      ![step3 dynamodb-scan.png](screenshots/step3/dynamodb-scan.png)

- Problems and solutions:
  - The browser showed "site can't be reached" right after the deploy. The load balancer's DNS name takes a few minutes to resolve, and the address must be typed as `http://` followed by the hostname, not the IP. We waited for DNS and checked with `curl`.
  - The `catalog` pod restarted twice while MySQL was starting. The readiness probe kept traffic away until the database was ready, so no user saw an error.
  - `aws dynamodb scan --max-items` failed with a missing-argument error. The flag needs a number, so we used `--max-items 3`.
  - Cart items only appear after adding a product in the browser. The first scan was empty until the first add.

### Step 4 - Jenkins CI/CD
- Objective: every push to `main` on GitHub builds the `ui` image, scans it for vulnerabilities, pushes it to ECR tagged with the build number, deploys it to EKS, and waits for the rollout to finish.
- Design choices:
  - **Jenkins on its own EC2 instance** (`t3.small`, Terraform-managed) with LabRole attached as an instance profile. No AWS access keys are stored on the server or in Git. `aws sts get-caller-identity` on the instance shows the LabRole assumed role.
  - **Webhook instead of polling.** GitHub sends a push event to `/github-webhook/`, so the build starts within seconds of the push.
  - **Image tagged with the Jenkins build number** (`retail-ui:3`), so every deployed image can be traced to one pipeline run.
  - **Trivy scan before the push.** It reports HIGH and CRITICAL findings. In this run it does not block the build (`--exit-code 0`), so the demo can complete. The `FAIL_ON_CRITICAL` build parameter switches the scan to a blocking gate.
  - **Rollback only after the deploy started.** If the pipeline fails before deployment, the running `ui` pods are left alone. This was a bug we fixed during the first builds (see problems below).
  - **Least privilege for deployment.** The Jenkins service account can change deployments only in the `retail` namespace, through `k8s/jenkins-rbac.yaml`.
- Commands / files: `infra/jenkins.tf`, `infra/jenkins-userdata.sh.tpl`, `Jenkinsfile`, `k8s/jenkins-rbac.yaml`, `kubectl rollout status deployment/ui -n retail`.
- Screenshots:
  - **jenkins-ec2-role.png**: the `shopops-jenkins` instance (t3.medium in this session), with IAM role LabRole and its security group `shopops-jenkins-sg`, 3/3 checks passed. Proves the server uses the lab role instead of static keys.

      ![step4 jenkins-ec2-role.png](screenshots/step4/jenkins-ec2-role.png)

  - **tools-on-jenkins.png**: `aws sts get-caller-identity` run on the Jenkins instance returns the `LabRole/i-03351439c1fc7630a` assumed role. Proves the instance profile works from the command line. The Docker, Trivy, and kubectl versions are not in this capture (see section 7).

      ![step4 tools-on-jenkins.png](screenshots/step4/tools-on-jenkins.png)

  - **jenkins-unlock.png**: the Jenkins sign-in page on port 8080, with the username field filled in and the password field empty. The first-run "Unlock Jenkins" page was completed before the screenshots were planned, so the sign-in page is shown instead.

      ![step4 jenkins-unlock.png](screenshots/step4/jenkins-unlock.png)

  - **jenkins-plugins.png**: the Update Center download progress, with Git, GitHub, GitHub Branch Source, Pipeline, and the Pipeline sub-plugins all marked Success. Proves the plugins the pipeline needs are installed.

      ![step4 jenkins-plugins.png](screenshots/step4/jenkins-plugins.png)

  - **job-config.png**: the `shopops-ui` job's Triggers section with **GitHub hook trigger for GITScm polling** ticked, and Pipeline definition set to "Pipeline script from SCM" with repository `https://github.com/Ayoub3434/shopops.git`. Proves the job is wired to the fork and to the webhook.

      ![step4 job-config.png](screenshots/step4/job-config.png)

  - **job-config-pipeline.png**: the Pipeline section with branch `*/main`, Script Path `Jenkinsfile`, and lightweight checkout enabled. Proves the job reads the pipeline definition from the repository.

      ![step4 job-config-pipeline.png](screenshots/step4/job-config-pipeline.png)

  - **github-webhook.png**: GitHub's Recent Deliveries for the push event at 11:00:19 UTC, with a green tick, response code 200, and "Completed in 0.07 seconds". Proves GitHub reached Jenkins on the webhook URL.

      ![step4 github-webhook.png](screenshots/step4/github-webhook.png)

  - **pipeline-stage-view.png**: build #3 with every stage green (Checkout SCM, Init, Build Docker Image, Trivy Security Scan, Push to Amazon ECR, Deploy to Amazon EKS, Post Actions), started by admin, total 7 min 3 s. Proves the full pipeline runs end to end.

      ![step4 pipeline-stage-view.png](screenshots/step4/pipeline-stage-view.png)

  - **trivy-report.png**: the Trivy result for `retail-ui:3`. The OS layer has 0 findings. The application jar `app/app.jar` has 6 findings (4 HIGH, 2 CRITICAL). Proves the scan runs on the pushed image and surfaces real findings.

      ![step4 trivy-report.png](screenshots/step4/trivy-report.png)

  - **ecr-image-tag.png**: the `retail-ui` repository with image tag `3`, created 11:25:35 UTC+1, 416.62 MB, scanned on push. Proves the pipeline pushed the image tagged with its build number.

      ![step4 ecr-image-tag.png](screenshots/step4/ecr-image-tag.png)

  - **kubectl-rollout.png**: `kubectl rollout status deployment/ui -n retail` returns `deployment "ui" successfully rolled out`. Proves the cluster accepted the new image and the rollout finished.

      ![step4 kubectl-rollout.png](screenshots/step4/kubectl-rollout.png)

  - **ui-before.png**: the storefront titled "Demo Store" with 1 item in the cart and the DynamoDB console in another tab. This is the state before the text change in step 4.8.

      ![step4 ui-before.png](screenshots/step4/ui-before.png)

  - **ui-after.png**: the storefront titled "Retail Store - ABC" with 2 items in the cart. Proves the change from Git reached the running application through the pipeline.

      ![step4 ui-after.png](screenshots/step4/ui-after.png)

- Problems and solutions:
  - **Jenkins apt key expired.** The repository's 2023 signing key expired on 2026-03-26, so `apt-get` refused the repository. Fixed by installing the 2026 key with a binary keyring. The user-data template was updated to match.
  - **Jenkins would not start on Java 17.** Jenkins needs Java 21 or newer, and Ubuntu 22.04 installed Java 17 by default. Fixed by installing Temurin 21 before Jenkins.
  - **Docker permission denied for the Jenkins service.** The `jenkins` user was added to the `docker` group after the service had started, and the running process did not pick up the new group. Fixed by restarting Jenkins.
  - **Rollback caused a second error.** In a failed build, the `post { failure }` block ran `kubectl rollout undo` even though the deploy had never started, and the kubectl call returned a Jenkins login page instead of a Kubernetes response. Fixed by setting a `DEPLOY_STARTED` flag and rolling back only after the deploy starts.
  - **Build #1 and #2 failed before build #3.** They are part of the evidence of the fixes above. Build #3 is the one shown in the screenshots.
  - **Trivy findings in the application jar.** The scan reports 2 CRITICAL and 4 HIGH findings in `app/app.jar`, which comes from the upstream Java dependencies. We kept the scan non-blocking for the lab and documented the findings as an action item (see section 5 and the post-mortem).
  - **Jenkins IP changed after rebuild.** The screenshots show the IP from this session. A later rebuild gave Jenkins a new IP, which required a new webhook URL and a fresh SSH host key (`ssh-keygen -R`).

### Step 5 - Prometheus and Grafana
- Objective: observe the cluster and the application at pod level, alert on a failing pod, keep the dashboard as code, and keep monitoring data on persistent volumes.
- Design choices:
  - **kube-prometheus-stack via Helm** (`ops/20-install-monitoring.sh`, `monitoring/values.yaml`) installs Prometheus, Alertmanager, Grafana, the operator, kube-state-metrics, and node-exporter in one release.
  - **Persistent gp3 volumes** for Prometheus (10 GiB), Alertmanager (2 GiB), and Grafana (5 GiB), through a `gp3` StorageClass backed by the EBS CSI driver. Data survives pod restarts.
  - **PrometheusRule `PodCrashLoopBackOff`** in the `shopops.pods` group (`monitoring/prometheus-rules.yaml`). It fires when a container in the `retail` namespace stays in `CrashLoopBackOff` for 2 minutes, and the alert is `critical`.
  - **Dashboard exported as JSON** (`monitoring/dashboards/k8s-namespace-pods.json`), so the dashboard can be recreated in any Grafana instance.
- Commands / files: `ops/20-install-monitoring.sh`, `monitoring/values.yaml`, `monitoring/prometheus-rules.yaml`, `monitoring/dashboards/k8s-namespace-pods.json`, `k8s/crashloop-test.yaml`, `kubectl port-forward` for Prometheus, Alertmanager, and Grafana.
- Screenshots:
  - **pvc-bound.png**: `kubectl get pvc -n monitoring` shows three claims with status Bound, gp3 storage class, and RWO access: `alertmanager-...-db` (2Gi), `monitoring-grafana` (5Gi), and `prometheus-...-db` (10Gi). Proves the monitoring data has persistent storage.

      ![step5 pvc-bound.png](screenshots/step5/pvc-bound.png)

  - **monitoring-pods.png**: `kubectl get pods -n monitoring` shows Alertmanager (2/2), Grafana (3/3), the operator, kube-state-metrics, two node-exporter pods, and Prometheus (2/2), all Running with 0 restarts. Proves the stack is healthy.

      ![step5 monitoring-pods.png](screenshots/step5/monitoring-pods.png)

  - **storageclass-gp3.png**: `kubectl get storageclass` lists `gp3` with provisioner `ebs.csi.aws.com`, reclaim policy Delete, WaitForFirstConsumer binding, and volume expansion enabled. Proves the gp3 class uses the EBS CSI driver installed in Step 2. The older `gp2` class is still present.

      ![step5 storageclass-gp3.png](screenshots/step5/storageclass-gp3.png)

  - **ebs-volumes.png**: the EC2 Volumes page lists the gp3 volumes behind the claims (2 GiB, 5 GiB, and 10 GiB, tagged with the PVC names). Proves the claims are real AWS EBS volumes. The three unnamed 30 GiB volumes are root volumes of the EC2 instances (the worker nodes and, most likely, the Jenkins instance).

      ![step5 ebs-volumes.png](screenshots/step5/ebs-volumes.png)

  - **grafana-dashboard.png**: the Kubernetes / Compute Resources / Namespace (Pods) dashboard, filtered to namespace `retail`, showing CPU utilisation (2.34%), memory utilisation (74.2%), and per-pod CPU for the `retail` pods. Proves Grafana reads live metrics from Prometheus.

      ![step5 grafana-dashboard.png](screenshots/step5/grafana-dashboard.png)

  - **prometheus-targets.png**: Prometheus Status > Target health at localhost:9090/targets, with the Grafana, Alertmanager, and API server targets all UP and their last scrape times. Proves Prometheus scrapes the monitoring endpoints.

      ![step5 prometheus-targets.png](screenshots/step5/prometheus-targets.png)

  - **rule-loaded.png**: the Alerts page filtered to `PodCrashLoopBackOff`, showing the `shopops.pods` group loaded from the PrometheusRule file, with the alert Inactive. Proves Prometheus loaded the custom rule.

      ![step5 rule-loaded.png](screenshots/step5/rule-loaded.png)

  - **alert-pending.png**: the same rule in the Pending state. The CrashLoopBackOff condition is true, but the alert has not held for its full `for` period yet. Proves the rule detects the crash loop.

      ![step5 alert-pending.png](screenshots/step5/alert-pending.png)

  - **alert-firing.png**: the rule in the Firing state, with the Alertmanager-facing group. Proves the alert fired after the pending period.

      ![step5 alert-firing.png](screenshots/step5/alert-firing.png)

  - **alertmanager.png**: the Alertmanager page, filtered to `namespace="retail"` and `alertname="PodCrashLoopBackOff"`, showing one critical alert for pod `crashloop-test`, container `crash`, reason `CrashLoopBackOff`. Proves the alert reached Alertmanager with the right labels for routing.

      ![step5 alertmanager.png](screenshots/step5/alertmanager.png)

- Problems and solutions:
  - **The Helm install timed out.** The admission job pod stayed Pending because the scheduler found no usable nodes. We removed the failed release with `helm uninstall` and `kubectl delete jobs`, checked node readiness, and retried with a longer timeout.
  - **The alert did not stay in Firing.** The test pod alternates between `Error` and `CrashLoopBackOff`, and only the second state matches the rule. The alert went Pending, then Inactive, then Pending again, and fired once the pod spent enough time in `CrashLoopBackOff`. This is why the Firing screenshot was taken during a Pending-to-Firing window.
  - **Grafana login.** The password was not stored in a file. We read it from the Kubernetes secret when needed and kept it out of screenshots.
  - **Monitoring UIs are not public.** Prometheus, Alertmanager, and Grafana are reached with `kubectl port-forward`, which is the intended setup for a lab with no public monitoring endpoint.
  - **Node capacity limited the install.** The monitoring install needed free CPU and memory on two `t3.medium` nodes, which is why we install monitoring after the retail pods are Running.

### Step 6 - CloudWatch, SNS, Lambda remediation
- Objective: when node CPU is high, record an incident automatically, without anyone watching a dashboard. The chain is CloudWatch alarm, then SNS topic, then Lambda, then DynamoDB for the incident record and S3 for the JSON archive.
- Design choices:
  - **Event-driven and serverless.** Lambda runs only when an alarm fires, so there is no server to keep running or pay for between incidents.
  - **SNS as the decoupling layer.** The alarm publishes to the topic `shopops-alerts`, and the Lambda subscribes to it. More subscribers (email, Slack) could be added later without changing the alarm.
  - **Explicit permission** for SNS to invoke the Lambda (`aws_lambda_permission`), restricted to this topic's ARN.
  - **DynamoDB for incident records** (`shopops-incidents`), so each incident can be queried by ID. **S3 for the JSON report** (`shopops-incident-reports-851725566824`), as the archive. The S3 write is blocked in this lab (see below).
  - **LabRole as the execution role**, since the lab does not allow creating roles.
- Commands / files: `infra/serverless.tf` (SNS topic, subscription, permission, alarm, Lambda), `infra/lambda/incident_handler.py`, `ops/30-test-alarm.sh`, `aws logs tail` with `MSYS_NO_PATHCONV=1` on Windows.
- Screenshots:
  - **alarm-ok.png**: the CloudWatch alarm list shows `shopops-eks-node-cpu-high` in OK with Actions enabled, last state update 15:09:35 UTC. Proves the alarm exists and is armed.

      ![step6 alarm-ok.png](screenshots/step6/alarm-ok.png)

  - **sns-subscription.png**: the SNS topic `shopops-alerts` has one subscription, protocol LAMBDA, status Confirmed. Proves the topic invokes the Lambda.

      ![step6 sns-subscription.png](screenshots/step6/sns-subscription.png)

  - **lambda-config.png**: the function `shopops-incident-handler` with two environment variables: `INCIDENTS_TABLE` = `shopops-incidents` and `REPORT_BUCKET` = `shopops-incident-reports-851725566824`. Proves the function is configured with the table and bucket names the code expects.

      ![step6 lambda-config.png](screenshots/step6/lambda-config.png)

  - **lambda-code.png**: the code source `incident_handler.py`, showing `lambda_handler(event, context)` and the DynamoDB table lookup. Proves the handler logic is deployed as code, not configured by hand.

      ![step6 lambda-code.png](screenshots/step6/lambda-code.png)

  - **test-script-output.png**: not captured before the teardown. The output of `./ops/30-test-alarm.sh` (plain SNS message, forced ALARM, scan of recent incidents) is described in section 7.
  - **alarm-in-alarm.png**: the alarm history shows the transitions OK to In alarm at 17:04:57 UTC (with the SNS action executed), then In alarm to OK at 17:06:10 UTC. Proves the alarm fires and recovers, and that each transition triggered the topic.

      ![step6 alarm-in-alarm.png](screenshots/step6/alarm-in-alarm.png)

  - **lambda-logs.png**: the CloudWatch log stream for the test run. It shows START and END entries, and a `[ERROR] NoSuchBucket` raised at `s3.put_object` (line 74 of `incident_handler.py`) because the reports bucket does not exist. Proves the function ran and where it stopped.

      ![step6 lambda-logs.png](screenshots/step6/lambda-logs.png)

  - **S3 archive step**: there is no bucket screenshot, because the bucket was never created. The Lambda log image above (`lambda-logs.png`) shows the failed S3 write and stands in for this step.
  - **incidents-table.png**: the DynamoDB table `shopops-incidents` scan returns 12 items, with `alarm_name`, `alarm_time`, `metric` (CPUUtilization or n/a), and `reason` columns. Proves the Lambda wrote incident records from the SNS messages.

      ![step6 incidents-table.png](screenshots/step6/incidents-table.png)

- Problems and solutions:
  - **The S3 archive could not be written.** `s3:CreateBucket` is denied for the lab role, so the Lambda's `put_object` fails with `NoSuchBucket`. The DynamoDB write succeeds before that step. The gap is documented, and the intended key format (`incidents/<timestamp>.json`) is in the code.
  - **Test incidents are labelled as simulated.** The test script forces the alarm into ALARM with `set-alarm-state`, so the records carry the reason "Demo: simulated", and the plain SNS test is recorded as `manual-test`. These are not real CPU events.
  - **Windows path conversion broke `aws logs tail`.** Git Bash rewrote the log group path (`/aws/lambda/...`) into a Windows path. Fixed with `MSYS_NO_PATHCONV=1`.
  - **Alarm needed to be reset.** After the forced test, the alarm returned to OK on its own once the real CPU metric was healthy.

### Step 7 - Autoscaling, rollback, post-mortem, cleanup
- Objective: scale the `ui` service automatically under load, recover from a bad release with a rollback, write a blameless post-mortem, and leave no billable resources after the session.
- Design choices:
  - **HPA on CPU** (`k8s/hpa-ui.yaml`): 2 to 5 replicas, target 50% CPU. It needs metrics-server (installed in Step 2) and CPU requests on the `ui` containers.
  - **Load generator as a separate deployment** (`k8s/load-generator.yaml`), so the load can be started and removed with one command.
  - **Rolling update with rollback** as the release-safety mechanism, instead of a blue-green setup, which would cost double the capacity.
  - **Cleanup order enforced**: delete the Kubernetes-created load balancer and volumes first, then Terraform destroy, then `verify-clean.sh`. This order came from the destroy failures in Step 7 (see problems).
- Commands / files: `kubectl top nodes`, `k8s/hpa-ui.yaml`, `k8s/load-generator.yaml`, `kubectl rollout history/undo/status`, `docs/postmortem.md`, `ops/cleanup.sh`, `ops/verify-clean.sh`.
- Screenshots:
  - **kubectl-top.png**: `kubectl top nodes` shows two nodes at 6% and 8% CPU, with 58% and 62% memory. Proves metrics-server works and gives the baseline before the load test.

      ![step7 kubectl-top.png](screenshots/step7/kubectl-top.png)

  - **hpa-before.png**: `kubectl apply -f k8s/hpa-ui.yaml` returns `horizontalpodautoscaler.autoscaling/ui created`, and the HPA watch shows `cpu: 2%/50%` with MINPODS 2, MAXPODS 5, REPLICAS 2. Proves the autoscaler is active and idle before the load.

      ![step7 hpa-before.png](screenshots/step7/hpa-before.png)

  - **hpa-scaling.png**: `kubectl get pods -n retail -w` during the load test. Three `load-generator` pods are running, and new `ui` pods move through Pending, ContainerCreating, and Running. Proves the HPA added pods under load.

      ![step7 hpa-scaling.png](screenshots/step7/hpa-scaling.png)

  - **hpa-scaledown.png**: the HPA watch over the whole test. CPU reaches 109% to 118% against the 50% target, REPLICAS rises from 2 to 5, and after the load generator is deleted CPU falls to 1% to 3% and REPLICAS returns to 2. Proves the autoscaler reacted in both directions. The scale-up and scale-down are in the same capture, so the file name is kept as in the RUNBOOK.

      ![step7 hpa-scaledown.png](screenshots/step7/hpa-scaledown.png)

  - **rollout-history.png**: `kubectl rollout history deployment/ui -n retail` lists revisions 1 to 5. Proves there are earlier revisions to roll back to.

      ![step7 rollout-history.png](screenshots/step7/rollout-history.png)

  - **bad-rollout.png**: after `kubectl set image` to a tag that does not exist, the `ui` pods `ui-7cc8b7744d-nndr9` and `ui-7cc8b7744d-smdzp` are `0/1 ImagePullBackOff`, and `ui-5d9897fc94-6spdk` is still `1/1 Running`. Proves a bad image does not replace running pods. Only one healthy old pod is shown, which is the reduced capacity noted in the post-mortem.

      ![step7 bad-rollout.png](screenshots/step7/bad-rollout.png)

  - **rollback.png**: `kubectl rollout undo deployment/ui -n retail` prints `deployment.apps/ui rolled back`, with a kubectl warning that the deployment was previously managed with `kubectl apply`. Proves the rollback works in one command, and records the annotation caveat.

      ![step7 rollback.png](screenshots/step7/rollback.png)

  - **cleanup-destroy.png**: the end of `terraform destroy` shows `Destroy complete! Resources: 23 destroyed.` after EKS, the internet gateway, the subnets, and the VPC were removed. Proves the infrastructure was removed completely.

      ![step7 cleanup-destroy.png](screenshots/step7/cleanup-destroy.png)

  - **verify-clean.png**: `ops/verify-clean.sh` lists no EKS clusters, no running EC2 instances, no load balancers, no unattached EBS volumes, no Elastic IPs, no NAT gateways, no ShopOps VPCs, and no ECR repositories. The only items left are the Terraform lock table `shopops-tf-lock` and the state bucket `shopops-tfstate-851725566824`, which are kept on purpose. The Lambda functions listed (`ModLabRole`, `RoleCreationFunction`, and others) belong to the lab, not to ShopOps.

      ![step7 verify-clean.png](screenshots/step7/verify-clean.png)

  - **final-budget.png**: the Learner Lab page shows the budget used as $0.8 of $50, with the session timer. Proves the project stayed far inside the lab budget.

      ![step7 final-budget.png](screenshots/step7/final-budget.png)

- Problems and solutions:
  - **Destroy failed repeatedly on dependencies.** The Kubernetes-created classic load balancer kept network interfaces and a security group inside the VPC, so the subnets, internet gateway, and VPC could not be deleted. Fixed by deleting the `ui` service first, waiting for AWS to release the interfaces, then deleting the security group before running destroy again. Each failed destroy cost about 20 minutes.
  - **Monitoring PVCs stayed in Terminating.** The Prometheus and Alertmanager custom resources kept their pods running, so the claims could not be released. Fixed by deleting those resources first, then the Helm release, then the namespace.
  - **Scale-up stopped at the node capacity limit.** Two `t3.medium` nodes did not have room for every `ui` replica, so one pod stayed Pending for a short time. The HPA's desired count is visible in the capture even when the pod is not yet scheduled.
  - **Rollback left a kubectl annotation mismatch.** Because the deployment had been changed with `kubectl apply` and then with `set image` and `rollout undo`, kubectl warned that future `apply` runs could behave unexpectedly. The fix is to deploy only through the pipeline or only with `apply`, not both.
  - **Test script output not captured.** The `ops/30-test-alarm.sh` output from Step 6 was not saved before the teardown, so Step 6 describes it in text.

## 4. Source code and configuration explained
| File | Role | Main parts to explain |
|---|---|---|
| `infra/versions.tf` | Providers and S3 backend | partial backend config (`backend.hcl`), provider pinning |
| `infra/main.tf` | Provider and LabRole lookup | `data` (not `resource`) for the lab role, since we can't create IAM roles |
| `infra/vpc.tf` | VPC, public subnets, IGW, routes | public subnets only, subnet tags for load balancers, no NAT (cost) |
| `infra/eks.tf` | Cluster, launch template, node group, add-ons | LabRole for cluster and nodes, metadata hop limit 2, STANDARD support, EBS CSI driver, metrics-server |
| `infra/ecr.tf` | Image repository | scan on push, force_delete for cleanup |
| `infra/dynamodb.tf` | carts and incidents tables | key schema, GSI `idx_global_customerId`, pay-per-request |
| `infra/jenkins.tf` + `jenkins-userdata.sh.tpl` | Jenkins EC2, security group, bootstrap | instance profile, security group rules, swap, Java 21, 2026 Jenkins key |
| `infra/serverless.tf` | SNS, Lambda, alarm, reports bucket reference | permission for SNS to invoke Lambda, alarm dimensions |
| `infra/lambda/incident_handler.py` | Incident handler | parsing the alarm, DynamoDB put_item, S3 put_object |
| `Jenkinsfile` | Pipeline | stages, environment variables, Trivy gate (FAIL_ON_CRITICAL), rollback only after deploy starts |
| `k8s/*.yaml` | Test and runtime manifests | gp3 StorageClass, RBAC for Jenkins, HPA, load generator, crash test |
| `monitoring/values.yaml`, `prometheus-rules.yaml` | Observability | PVC sizing, selectors, PromQL for CrashLoopBackOff |
| `ops/*.sh` | Automation | bootstrap state, deploy, monitoring install, alarm test, cleanup, verify |

**Excerpt: deploy stage of the `Jenkinsfile`** (the step that puts the new image into the cluster):

```groovy
stage('Deploy to Amazon EKS') {
  steps {
    sh '''
      aws eks update-kubeconfig --name $CLUSTER --region $AWS_REGION
      kubectl set image deployment/$DEPLOYMENT "*=$IMAGE" -n $NAMESPACE
      kubectl rollout status deployment/$DEPLOYMENT -n $NAMESPACE --timeout=180s
    '''
  }
}
```

Line by line:
- `aws eks update-kubeconfig`: writes the cluster credentials for this run, using the LabRole on the Jenkins instance. No keys are stored.
- `kubectl set image deployment/$DEPLOYMENT "*=$IMAGE"`: points every container in the `ui` deployment to the new image (`retail-ui:<build number>`). The `*` matches any container name.
- `kubectl rollout status ... --timeout=180s`: waits until the new pods are ready. If they are not ready within 3 minutes, the stage fails, which triggers the rollback logic in the `post` block.

## 5. Security and FinOps
- **No AWS access keys in Git.** Every service uses LabRole through the instance profile (Jenkins) or the cluster and node role (EKS, Lambda). Keys live only in the local Learner Lab credentials file.
- **Network access.**
  - SSH (port 22) on the Jenkins instance is limited to `admin_cidr` from `infra/terraform.tfvars`.
  - Port 8080 (Jenkins UI and GitHub webhook) is open to the internet, because GitHub must reach the webhook. This is a lab trade-off. In production the webhook would sit behind HTTPS and an ALB, with access limited to GitHub's published hook addresses.
  - The EKS API endpoint is public for the lab, so `kubectl` works from the laptop.
- **Metadata hop limits.** The EKS worker nodes set the instance metadata hop limit to 2 (`infra/eks.tf`), so pods can reach the metadata service through the node. The Jenkins instance sets it to 1 (`infra/jenkins.tf`).
- **Least privilege in the cluster.** The Jenkins deploy permissions are a Role in the `retail` namespace (`k8s/jenkins-rbac.yaml`), bound to one group. Jenkins cannot change anything in other namespaces.
- **Scanning.** Trivy scans the image in the pipeline before the push (`Jenkinsfile`), and ECR scans each image on push (`infra/ecr.tf`).
- **Cost (actual, from the Learner Lab counter).** The final counter shows **$0.8 used of $50** with the session timer running. The Step 1 `my budget` alert at $10 stayed Healthy throughout. Cost stays low because of three choices: public subnets only (no NAT Gateway, about $35 per month), a managed node group of two `t3.medium` nodes, and cleanup at the end of every session.
- **Cleanup proof.** Each session ended with `ops/cleanup.sh`, followed by `ops/verify-clean.sh`, which lists no billable resource except the Terraform state bucket and lock table.

Evidence:

![Learner Lab budget counter](screenshots/step7/final-budget.png)

![Terraform destroy complete](screenshots/step7/cleanup-destroy.png)

![verify-clean output](screenshots/step7/verify-clean.png)

## 6. Observability comparison: CloudWatch vs Prometheus/Grafana
CloudWatch observes AWS-managed infrastructure, such as node CPU from EC2, and can trigger AWS actions (SNS, Lambda) without running anything in the cluster. Prometheus scrapes metrics from inside the cluster, including pod restarts, container states, and resource use per namespace, and evaluates rules at that level. In ShopOps, the CloudWatch alarm reacts to node CPU and starts a serverless path, while the Prometheus rule `PodCrashLoopBackOff` detects a failing application pod in the `retail` namespace. Together they cover the infrastructure and the workload.

## 7. Problems and lessons learned
Lab-imposed restrictions (documented with exact errors):
- `s3:CreateBucket` explicitly denied for the lab user. The incident archive bucket could not be created, so the Lambda S3 write fails with `NoSuchBucket`. The DynamoDB write works. Documented as a gap in `step6/lambda-logs.png`, which shows the `NoSuchBucket` error.
- `s3:GetBucketObjectLockConfiguration` denied by a service control policy. The AWS provider reads this on every `aws_s3_bucket`, so the reports bucket was moved out of Terraform.
- `ec2:DescribeInstances` denied for LabRole by a service control policy. In one session, the EKS worker nodes could not finish joining the cluster, so pods stayed Pending. The fix is an instructor-level change to the policy, so the rebuild had to wait.

Technical problems solved:
- Jenkins apt repository: the 2023 signing key expired on 2026-03-26. Fixed by using the 2026 key and a binary keyring.
- Jenkins would not start on Ubuntu 22.04 with its default Java 17. Fixed by installing Temurin 21 before Jenkins.
- Docker socket permission denied for the Jenkins service user. Fixed by restarting Jenkins after group membership changed.
- Destroy blocked by dependencies: the Kubernetes-created classic load balancer kept network interfaces and a security group in the VPC. Fixed by deleting the service first and waiting for the interfaces to be released.
- Monitoring install timed out on a Pending admission job. Fixed by clearing the failed release and checking node capacity and readiness.
- Git Bash rewrites paths starting with `/`, which broke AWS log group names. Fixed with `MSYS_NO_PATHCONV=1`.
- Rollback could roll back a healthy deployment after a gate failure. Fixed by running the rollback only when the deploy stage started.

Lessons learned: order matters for destroy (delete Kubernetes-created load balancers and volumes before Terraform); verify each dependency before a long apply; the deployment template must match the running infrastructure.

## 8. Conclusion and improvements for production
Private subnets with NAT or VPC endpoints, IRSA or EKS Pod Identity instead of a shared role, Secrets Manager for credentials, HTTPS with ACM and an ALB ingress, a blocking Trivy gate, GitOps for deployments, and separate dev, staging, and production environments.