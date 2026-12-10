#!/bin/bash
# Bootstraps Jenkins + Docker + Trivy + kubectl + AWS CLI on Ubuntu 22.04. Log: /var/log/user-data.log
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1
export DEBIAN_FRONTEND=noninteractive

# 2 GB swap as a safety net: t3.medium has 4 GB RAM and the Java build of the UI is memory hungry
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

apt-get update -y
apt-get install -y ca-certificates curl gnupg unzip git openjdk-17-jre docker.io

# AWS CLI v2
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
unzip -q /tmp/awscliv2.zip -d /tmp
/tmp/aws/install

# kubectl (same minor version as the cluster)
KUBECTL_VERSION=$(curl -fsSL https://dl.k8s.io/release/stable-${kube_minor}.txt)
curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl"
chmod +x /usr/local/bin/kubectl

# Trivy
curl -fsSL https://aquasecurity.github.io/trivy-repo/deb/public.key | gpg --dearmor -o /usr/share/keyrings/trivy.gpg
echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" > /etc/apt/sources.list.d/trivy.list

# Jenkins LTS
curl -fsSL https://pkg.jenkins.io/debian-stable/jenkins.io-2023.key -o /usr/share/keyrings/jenkins-keyring.asc
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" > /etc/apt/sources.list.d/jenkins.list

apt-get update -y
apt-get install -y trivy jenkins

# Jenkins must be able to run docker
usermod -aG docker jenkins
usermod -aG docker ubuntu
echo 'AWS_DEFAULT_REGION=us-east-1' >> /etc/environment

systemctl enable --now docker
systemctl restart jenkins
systemctl enable jenkins

echo "BOOTSTRAP DONE"
