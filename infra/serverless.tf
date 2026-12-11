# ---------- CloudWatch alarm -> SNS -> Lambda -> DynamoDB + S3 ----------
resource "aws_sns_topic" "alerts" {
  name = "${var.project}-alerts"
}


data "archive_file" "incident_lambda" {
  type        = "zip"
  source_file = "${path.module}/lambda/incident_handler.py"
  output_path = "${path.module}/build/incident_handler.zip"
}

resource "aws_lambda_function" "incident_handler" {
  function_name    = "${var.project}-incident-handler"
  role             = data.aws_iam_role.lab_role.arn # LabRole (cannot create roles in Learner Lab)
  runtime          = "python3.12"
  handler          = "incident_handler.lambda_handler"
  filename         = data.archive_file.incident_lambda.output_path
  source_code_hash = data.archive_file.incident_lambda.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      INCIDENTS_TABLE = aws_dynamodb_table.incidents.name
      REPORT_BUCKET   = local.reports_bucket
    }
  }
}

resource "aws_lambda_permission" "from_sns" {
  statement_id  = "AllowExecutionFromSNS"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.incident_handler.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.alerts.arn
}

resource "aws_sns_topic_subscription" "lambda" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.incident_handler.arn
}

# CPU of the worker nodes (aggregated over the node group's Auto Scaling Group)
resource "aws_cloudwatch_metric_alarm" "node_cpu_high" {
  alarm_name          = "${var.project}-eks-node-cpu-high"
  alarm_description   = "Average CPU of EKS worker nodes above ${var.cpu_alarm_threshold}%"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.cpu_alarm_threshold
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    AutoScalingGroupName = aws_eks_node_group.workers.resources[0].autoscaling_groups[0].name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}
