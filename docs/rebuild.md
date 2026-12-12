I'll check the deploy, monitoring, and test scripts first so the runbook uses the exact commands and arguments they expect.

Here's the runbook. The main constraint is the nodes-joining issue from earlier. Nothing here works around it, so check it first.

## Time budget

| Phase | Time | Can run in parallel? |
|---|---|---|
| Terraform apply (EKS, VPC, Jenkins, DynamoDB, SNS, Lambda) | 15–20 min | Set up the Jenkins browser steps while it runs |
| Nodes join and become Ready | 3–5 min | No |
| Retail app deploy | 5–10 min | No (needs nodes) |
| Monitoring install | 5–10 min | Start after retail pods are Running |
| Jenkins setup (browser) and one pipeline build | 15–20 min | Build runs in the background |

Start about 50 minutes before the demo.

## Step 0: Before you start (2 minutes)

```bash
aws sts get-caller-identity
curl -s https://checkip.amazonaws.com
grep admin_cidr infra/terraform.tfvars
```

- Update `admin_cidr` if your IP changed.
- Check that `infra/backend.hcl` still exists locally.
- Check that the Lab timer has at least 90 minutes left.
- Push the latest `Jenkinsfile` (with the `DEPLOY_STARTED` fix) and the template changes to GitHub, so the pipeline you build uses them.

## Step 1: Infrastructure

```bash
cd infra
terraform init -backend-config=backend.hcl
terraform apply
cd ..
```

Then refresh the kubeconfig and wait for nodes:

```bash
aws eks update-kubeconfig --name eks-shopops --region us-east-1
kubectl get nodes
```

**Stop here if the nodes don't show `Ready` within about 10 minutes of the apply finishing.** Check the node bootstrap log for the `ec2:DescribeInstances` denial. If it's still there, the demo can't run until your instructor fixes the policy.

Also note the outputs: Jenkins public IP and webhook URL.

## Step 2: Retail app

```bash
bash ops/10-deploy-retail.sh
kubectl get pods -n retail
```

Wait until all pods show `1/1 Running`. The script prints the UI URL. DNS takes 2 to 3 minutes to resolve, so wait before opening it in the browser.

Optional, for the autoscaling part of the demo:

```bash
kubectl apply -f k8s/hpa-ui.yaml
```

## Step 3: Monitoring

```bash
GRAFANA_PASSWORD='choose-a-password' bash ops/20-install-monitoring.sh
kubectl get pods -n monitoring
```

Run this only after the retail pods are Running. If the install times out, run `helm uninstall monitoring -n monitoring` and `kubectl delete jobs --all -n monitoring`, then retry.

## Step 4: Jenkins (browser, while the apply runs)

1. Connect to the instance:
   ```bash
   ssh -i ../labsuser.pem ubuntu@<jenkins-ip>
   sudo cloud-init status --wait
   sudo systemctl is-active jenkins
   sudo cat /var/lib/jenkins/secrets/initialAdminPassword
   ```
   If SSH reports a changed host key, run `ssh-keygen -R <jenkins-ip>` first.
2. Open `http://<jenkins-ip>:8080`, paste the password, install the suggested plugins, and add the **GitHub** and **Pipeline** plugins.
3. Create the job `shopops-ui`: New Item → Pipeline. Under **Build Triggers**, tick **GitHub hook trigger for GITScm polling**. Under **Pipeline**, choose **Pipeline script from SCM**, Git, your repository URL, branch `*/main`, and Script Path `Jenkinsfile`. Save.
4. In your GitHub fork, add the webhook with the payload URL `http://<jenkins-ip>:8080/github-webhook/`, content type `application/json`, and the push event.
5. Click **Build Now** once, so the pipeline is ready. The build takes about 8 to 12 minutes, so start it early.

## Step 5: CloudWatch and remediation check

The alarm, SNS topic, and Lambda are created by Step 1. To show the chain live without waiting for real CPU load:

```bash
bash ops/30-test-alarm.sh
```

The script publishes a test message, forces the alarm into ALARM, and shows the new DynamoDB records. The S3 archive step still fails with `NoSuchBucket` because of the lab's `CreateBucket` restriction. Say so during the demo, and show the Lambda log to explain it.

On Windows, put `MSYS_NO_PATHCONV=1` in front of any `aws logs` command, or the log group name will break.

## Pre-demo checklist

Run this in a few minutes before the demo:

```bash
kubectl get nodes
kubectl get pods -A | grep -v Running | grep -v Completed
kubectl get svc ui -n retail
kubectl get pvc -n monitoring
aws cloudwatch describe-alarms --alarm-names shopops-eks-node-cpu-high --query 'MetricAlarms[0].StateValue' --output text
```

Then open these in separate terminals and leave them running:

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093
```

Open these browser tabs before you start presenting:

- The store at `http://<ui-hostname>`
- Grafana at `http://localhost:3000`, showing the `Namespace (Pods)` dashboard
- Prometheus Alerts at `http://localhost:9090/alerts`
- Jenkins at `http://<jenkins-ip>:8080`, with the last build
- The CloudWatch alarm page and the DynamoDB `shopops-incidents` table

Keep the Grafana password off screen.

## After the demo

```bash
kubectl delete svc ui -n retail
kubectl delete pvc --all -n retail
kubectl delete pvc --all -n monitoring
sleep 120
bash ops/cleanup.sh
bash ops/verify-clean.sh
```

Run cleanup before the lab timer ends, since the EKS control plane and the nodes keep billing while they run.