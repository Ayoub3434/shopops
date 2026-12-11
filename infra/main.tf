provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Course    = "devops-aws-univ-constantine2"
    }
  }
}

data "aws_caller_identity" "current" {}

# Learner Lab: we cannot create IAM roles, so we REUSE the pre-created ones.
data "aws_iam_role" "lab_role" {
  name = "LabRole"
}

data "aws_iam_instance_profile" "lab" {
  name = "LabInstanceProfile"
}

locals {
  reports_bucket = "${var.project}-incident-reports-${data.aws_caller_identity.current.account_id}"
}