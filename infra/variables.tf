variable "region" {
  description = "AWS region (Learner Lab only allows us-east-1 / us-west-2)"
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project tag / name prefix"
  type        = string
  default     = "shopops"
}

variable "cluster_name" {
  type    = string
  default = "eks-shopops"
}

variable "eks_version" {
  description = "Kubernetes version. MUST be in EKS *standard* support (extended support costs 6x more). Check: aws eks describe-cluster-versions"
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "node_instance_type" {
  type    = string
  default = "t3.medium"
}

variable "node_desired" {
  description = "Worker nodes. Use 3 if pods stay Pending (t3.medium = max 17 pods per node)."
  type        = number
  default     = 2
}

variable "node_min" {
  type    = number
  default = 1
}

variable "node_max" {
  type    = number
  default = 3
}

variable "key_name" {
  description = "EC2 key pair for Jenkins SSH. Learner Lab provides 'vockey'."
  type        = string
  default     = "vockey"
}

variable "admin_cidr" {
  description = "Your public IP in CIDR form (e.g. 41.200.1.2/32) - used for SSH to Jenkins. Find it: curl ifconfig.me"
  type        = string
}

variable "jenkins_http_cidrs" {
  description = "Who can reach Jenkins on 8080 (GitHub webhooks come from many IPs, so default is open; Jenkins itself requires login)."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "cpu_alarm_threshold" {
  type    = number
  default = 75
}
