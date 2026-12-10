# Blameless Post-Mortem - \<incident title>
**Date:** \<date> | **Duration:** \<x min> | **Severity:** \<low/medium/high> | **Authors:** \<team>

## Summary
One or two sentences: what happened and what the user impact was.
(Suggested real incident for ShopOps: a deployment with a non-existent image tag -> ImagePullBackOff, rolled back; or the CPU alarm during the HPA load test.)

## Impact
Which service, how many requests/users (in the lab: the UI during the load test or failed rollout), for how long.

## Timeline (UTC)
| Time | Event |
|---|---|
| hh:mm | Change deployed / load test started |
| hh:mm | Alert fired (Prometheus / CloudWatch) |
| hh:mm | Incident record appeared in DynamoDB `shopops-incidents` |
| hh:mm | Rollback (`kubectl rollout undo`) / scale-out by HPA |
| hh:mm | Service healthy again |

## Root cause
Technical cause described as a system property, not a person (e.g. "the pipeline allows deploying a tag that was never pushed").

## What went well
- Detection by ... ; automatic rollback; incident archived in S3 ...

## What went poorly / where we were lucky
-

## Action items
| Action | Type (prevent/detect/mitigate) | Owner | Due |
|---|---|---|---|
| Add Trivy gate (`FAIL_ON_CRITICAL=true`) | prevent | | |
| Add readiness probe check before rollout | prevent | | |

## Lessons learned
