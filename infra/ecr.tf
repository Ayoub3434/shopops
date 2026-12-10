# Registry for the image built by Jenkins. Add more names here if you also build other services.
locals {
  ecr_repos = ["retail-ui"]
}

resource "aws_ecr_repository" "repos" {
  for_each             = toset(local.ecr_repos)
  name                 = each.key
  force_delete         = true # lets `terraform destroy` remove repos that still contain images
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true # second layer of scanning, besides Trivy in Jenkins
  }
}
