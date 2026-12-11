#requires -Version 5.1
# Exercise CloudWatch alarm -> SNS -> Lambda -> DynamoDB + S3 without waiting for real CPU load.
$ErrorActionPreference = "Stop"

function Check-LastExit { param([string]$What) if ($LASTEXITCODE -ne 0) { throw "$What failed (exit $LASTEXITCODE)" } }

Set-Location (Resolve-Path (Join-Path $PSScriptRoot "../infra"))

$ALARM  = (terraform output -raw alarm_name).Trim();       Check-LastExit "terraform output alarm_name"
$TOPIC  = (terraform output -raw sns_topic_arn).Trim();    Check-LastExit "terraform output sns_topic_arn"
$TABLE  = (terraform output -raw incidents_table).Trim();  Check-LastExit "terraform output incidents_table"
$BUCKET = (terraform output -raw reports_bucket).Trim();   Check-LastExit "terraform output reports_bucket"

Write-Host ">> 1) Plain SNS test message"
aws sns publish --topic-arn $TOPIC --subject "manual test" --message "Manual test from ops/30-test-alarm.ps1"
Check-LastExit "aws sns publish"

Write-Host ">> 2) Force the real CloudWatch alarm into ALARM state"
aws cloudwatch set-alarm-state --alarm-name $ALARM --state-value ALARM --state-reason "Demo: simulated CPU > 75%"
Check-LastExit "aws cloudwatch set-alarm-state"
Start-Sleep -Seconds 15
aws cloudwatch describe-alarms --alarm-names $ALARM --query 'MetricAlarms[0].[AlarmName,StateValue]' --output text
Check-LastExit "aws cloudwatch describe-alarms"

Write-Host ">> 3) Results"
aws dynamodb scan --table-name $TABLE --query 'Items[].[id.S,state.S,severity.S]' --output table
aws s3 ls "s3://$BUCKET/incidents/" --recursive
$lambdaName = (terraform output -raw lambda_name).Trim()
Write-Host "Lambda logs: aws logs tail /aws/lambda/$lambdaName --since 10m"