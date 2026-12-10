# ---------- Jenkins server (EC2 t3.medium: 2 vCPU, 4 GB RAM) ----------
# t3.small (2 GB RAM) struggles with the Java/Maven build of the UI image; t3.medium is the safe size.
variable "jenkins_instance_type" {
  description = "EC2 type for Jenkins"
  type        = string
  default     = "t3.medium"
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_security_group" "jenkins" {
  name        = "${var.project}-jenkins-sg"
  description = "Jenkins: SSH from admin IP, HTTP 8080 for UI and GitHub webhook"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH (admin only)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description = "Jenkins UI + GitHub webhook"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = var.jenkins_http_cidrs
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-jenkins-sg" }
}

resource "aws_instance" "jenkins" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.jenkins_instance_type
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.jenkins.id]
  key_name                    = var.key_name
  iam_instance_profile        = data.aws_iam_instance_profile.lab.name # LabRole -> no static AWS keys
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/jenkins-userdata.sh.tpl", {
    kube_minor = var.eks_version
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_size = 30 # Docker images + Trivy DB
    volume_type = "gp3"
  }

  tags = { Name = "${var.project}-jenkins" }
}

# Elastic IP: keeps the GitHub webhook URL stable across stop/start. Destroyed with everything else.
resource "aws_eip" "jenkins" {
  domain     = "vpc"
  instance   = aws_instance.jenkins.id
  depends_on = [aws_internet_gateway.igw]
  tags       = { Name = "${var.project}-jenkins-eip" }
}
