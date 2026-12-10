output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --name ${aws_eks_cluster.shopops.name} --region ${var.region}"
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.repos : k => r.repository_url }
}

output "jenkins_public_ip" {
  value = aws_eip.jenkins.public_ip
}

output "jenkins_url" {
  value = "http://${aws_eip.jenkins.public_ip}:8080"
}

output "github_webhook_url" {
  value = "http://${aws_eip.jenkins.public_ip}:8080/github-webhook/"
}

output "jenkins_ssh" {
  value = "ssh -i labsuser.pem ubuntu@${aws_eip.jenkins.public_ip}"
}

output "carts_table" {
  value = aws_dynamodb_table.carts.name
}

output "incidents_table" {
  value = aws_dynamodb_table.incidents.name
}

output "reports_bucket" {
  value = aws_s3_bucket.reports.bucket
}

output "sns_topic_arn" {
  value = aws_sns_topic.alerts.arn
}

output "alarm_name" {
  value = aws_cloudwatch_metric_alarm.node_cpu_high.alarm_name
}

output "lambda_name" {
  value = aws_lambda_function.incident_handler.function_name
}
