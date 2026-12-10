#!/usr/bin/env bash
# Fast way to exercise CloudWatch alarm -> SNS -> Lambda -> DynamoDB + S3 without waiting for real CPU load.
set -euo pipefail
cd "$(dirname "$0")/../infra"
ALARM=$(terraform output -raw alarm_name)
TOPIC=$(terraform output -raw sns_topic_arn)
TABLE=$(terraform output -raw incidents_table)
BUCKET=$(terraform output -raw reports_bucket)

echo ">> 1) Plain SNS test message"
aws sns publish --topic-arn "$TOPIC" --subject "manual test" --message "Manual test from ops/30-test-alarm.sh"

echo ">> 2) Force the real CloudWatch alarm into ALARM state"
aws cloudwatch set-alarm-state --alarm-name "$ALARM" --state-value ALARM --state-reason "Demo: simulated CPU > 75%"
sleep 15
aws cloudwatch describe-alarms --alarm-names "$ALARM" --query 'MetricAlarms[0].[AlarmName,StateValue]' --output text

echo ">> 3) Results"
aws dynamodb scan --table-name "$TABLE" --query 'Items[].[id.S,state.S,severity.S]' --output table
aws s3 ls "s3://$BUCKET/incidents/" --recursive
echo "Lambda logs: aws logs tail /aws/lambda/$(terraform output -raw lambda_name) --since 10m"
