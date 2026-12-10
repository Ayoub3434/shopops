# ---------- EKS control plane ----------
resource "aws_eks_cluster" "shopops" {
  name     = var.cluster_name
  role_arn = data.aws_iam_role.lab_role.arn # LabRole
  version  = var.eks_version

  vpc_config {
    subnet_ids              = aws_subnet.public[*].id
    endpoint_public_access  = true
    endpoint_private_access = false
  }

  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true # whoever runs terraform becomes cluster admin
  }

  # Stay on STANDARD support: never silently enter paid extended support.
  upgrade_policy {
    support_type = "STANDARD"
  }

  depends_on = [aws_internet_gateway.igw]
}

# ---------- Launch template for worker nodes ----------
# hop limit = 2 is REQUIRED: pods (EBS CSI driver, carts -> DynamoDB) obtain the node role (LabRole)
# credentials through the instance metadata service, which is one network hop further than the node itself.
resource "aws_launch_template" "workers" {
  name_prefix = "${var.project}-workers-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = 30
      volume_type           = "gp3"
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.project}-worker" }
  }
}

resource "aws_eks_node_group" "workers" {
  cluster_name    = aws_eks_cluster.shopops.name
  node_group_name = "${var.project}-workers"
  node_role_arn   = data.aws_iam_role.lab_role.arn # LabRole
  subnet_ids      = aws_subnet.public[*].id
  instance_types  = [var.node_instance_type]
  ami_type        = "AL2023_x86_64_STANDARD"

  scaling_config {
    desired_size = var.node_desired
    min_size     = var.node_min
    max_size     = var.node_max
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.workers.id
    version = aws_launch_template.workers.latest_version
  }

  depends_on = [aws_route_table_association.public]
}

# ---------- Add-ons ----------
# EBS CSI driver: lets Kubernetes create EBS volumes (gp3) for Prometheus/Grafana.
resource "aws_eks_addon" "ebs_csi" {
  cluster_name                = aws_eks_cluster.shopops.name
  addon_name                  = "aws-ebs-csi-driver"
  resolve_conflicts_on_create = "OVERWRITE"
  depends_on                  = [aws_eks_node_group.workers]
}

# metrics-server: required by the HorizontalPodAutoscaler (kubectl top / HPA).
resource "aws_eks_addon" "metrics_server" {
  cluster_name                = aws_eks_cluster.shopops.name
  addon_name                  = "metrics-server"
  resolve_conflicts_on_create = "OVERWRITE"
  depends_on                  = [aws_eks_node_group.workers]
}
