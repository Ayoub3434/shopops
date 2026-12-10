# Defense preparation - questions you must be able to answer

**Architecture & choices**
- Why Terraform and a remote backend? State shared, versioned in S3, locked with DynamoDB so two `apply` cannot run at once; whole stack destroyable = cost control.
- Why public subnets? NAT Gateway ~ $35/month + data cost. Risk: nodes have public IPs; mitigated because the cluster security group only allows intra-cluster traffic and only the LoadBalancer is exposed. Production: private subnets + NAT + VPC endpoints.
- Why Jenkins (and not GitHub Actions)? Required by the project; self-hosted, runs inside the VPC with an instance profile, so no AWS secrets are stored in GitHub. Trade-off: we operate the server.
- Why DynamoDB for carts, in-cluster MySQL/Redis for the rest? Managed, serverless, pay-per-request (no idle cost) vs RDS (~$15+/month per instance).
- Why a launch template with hop limit 2? Pods reach the node role via IMDS, one extra hop.
- What is a managed node group / EBS CSI driver / metrics-server for? Managed EC2 lifecycle; create EBS volumes for PVCs; resource metrics for HPA.

**CI/CD & security**
- Explain each Jenkins stage and why Trivy is *before* the push. Why `--exit-code 0` by default and what does `FAIL_ON_CRITICAL` do?
- How does Jenkins authenticate to AWS and to Kubernetes? Instance profile (LabRole) -> `aws eks get-token`; in Kubernetes LabRole appears as group `system:nodes`, restricted by `k8s/jenkins-rbac.yaml` to the retail namespace.
- Why unique image tags (build number) instead of `latest`? Traceability, deterministic rollbacks.
- What happens if the rollout fails? `post { failure }` runs `kubectl rollout undo`.

**Kubernetes**
- Liveness vs readiness probe. Rolling update (maxSurge/maxUnavailable) and rollback (ReplicaSet history).
- What does the HPA need? metrics-server + CPU *requests* on the pods. Formula: desired = ceil(current * currentUtil / targetUtil).

**Observability & serverless**
- Prometheus (pull, pod/app level, PromQL) vs CloudWatch (AWS-native, infrastructure level, alarms on EC2/AWS services). Why both?
- Why PVCs for Prometheus/Grafana? Data survives pod restarts.
- Walk through the event chain alarm -> SNS -> Lambda. How does the Lambda get permissions? LabRole execution role; SNS needs a Lambda permission to invoke it.

**FinOps / production**
- Show the cost table and the cleanup verification. What would you change for production? Private subnets, IRSA/Pod Identity, Secrets Manager, HTTPS (ACM + ALB), blocking Trivy, GitOps (Argo CD), managed Prometheus/Grafana.
