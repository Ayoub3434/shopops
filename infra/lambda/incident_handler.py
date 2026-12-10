"""
ShopOps incident handler.

Trigger : SNS topic that receives CloudWatch alarm state changes (or a manual test message).
Actions : 1) write an incident record to DynamoDB   (table: INCIDENTS_TABLE)
          2) archive a full JSON report in S3        (bucket: REPORT_BUCKET)
Permissions come from LabRole (Learner Lab does not allow creating IAM roles).
"""
import datetime
import json
import os
import uuid

import boto3

dynamodb = boto3.resource("dynamodb")
s3 = boto3.client("s3")

TABLE_NAME = os.environ["INCIDENTS_TABLE"]
BUCKET = os.environ["REPORT_BUCKET"]


def _parse_message(raw):
    """CloudWatch sends JSON with AlarmName/NewStateValue...; a manual test may send plain text."""
    try:
        data = json.loads(raw)
        if isinstance(data, dict) and "AlarmName" in data:
            return data
    except (TypeError, ValueError):
        pass
    return {
        "AlarmName": "manual-test",
        "NewStateValue": "ALARM",
        "NewStateReason": str(raw)[:500],
        "Trigger": {},
    }


def lambda_handler(event, context):
    table = dynamodb.Table(TABLE_NAME)
    processed = []

    for record in event.get("Records", []):
        sns = record["Sns"]
        alarm = _parse_message(sns.get("Message"))
        now = datetime.datetime.now(datetime.timezone.utc)
        incident_id = "{:%Y%m%dT%H%M%SZ}-{}".format(now, uuid.uuid4().hex[:8])

        state = alarm.get("NewStateValue", "UNKNOWN")
        trigger = alarm.get("Trigger", {}) or {}

        item = {
            "id": incident_id,
            "alarm_name": alarm.get("AlarmName", "unknown"),
            "state": state,
            "severity": "HIGH" if state == "ALARM" else "INFO",
            "status": "OPEN" if state == "ALARM" else "RESOLVED",
            "reason": alarm.get("NewStateReason", "")[:1000],
            "metric": str(trigger.get("MetricName", "n/a")),
            "threshold": str(trigger.get("Threshold", "n/a")),  # str: DynamoDB rejects Python floats
            "region": alarm.get("Region", "n/a"),
            "alarm_time": alarm.get("StateChangeTime", now.isoformat()),
            "received_at": now.isoformat(),
            "sns_message_id": sns.get("MessageId", "n/a"),
            "recommended_action": (
                "Check 'kubectl top nodes' and the HPA; scale the node group if load is legitimate."
                if state == "ALARM"
                else "No action required - alarm returned to OK."
            ),
        }
        table.put_item(Item=item)

        key = "incidents/{:%Y/%m/%d}/{}.json".format(now, incident_id)
        s3.put_object(
            Bucket=BUCKET,
            Key=key,
            Body=json.dumps({"incident": item, "raw_alarm": alarm}, indent=2).encode("utf-8"),
            ContentType="application/json",
        )

        print("Incident {} stored in DynamoDB and s3://{}/{}".format(incident_id, BUCKET, key))
        processed.append(incident_id)

    return {"processed": processed}
