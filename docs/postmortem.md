# Blameless Post-Mortem - Bad image tag deployed to `ui` (failed rollout, rolled back)
**Date:** 2026-12-11 | **Duration:** about 10 min (until rollback completed) | **Severity:** low (lab environment, no user traffic affected) | **Authors:** ShopOps team (Ayoub)

## Summary
A deployment updated the `ui` deployment to an image tag that does not exist (`nginx:does-not-exist`). The new pods could not pull their image and stayed in `ImagePullBackOff`, while the previous `ui` pods kept serving. The change was reverted with `kubectl rollout undo`.

## Impact
Service: `ui` in the `retail` namespace. No user-facing outage: the rolling update did not remove the healthy pods, so the old version kept serving throughout. The bad pods existed for a few minutes until rollback.

## Timeline (UTC)
| Time  | Event                                                                                     |
| ----- | ----------------------------------------------------------------------------------------- |
| 20:31 | `kubectl rollout history deployment/ui -n retail` captured as baseline                    |
| 20:32 | Bad change deployed: `kubectl set image deployment/ui "*=nginx:does-not-exist" -n retail` |
| 20:33 | New pod reported `ImagePullBackOff` / `ErrImagePull`; old pods still `Running`            |
| 20:36 | Rollback: `kubectl rollout undo deployment/ui -n retail`                                  |
| 20:37 | `kubectl rollout status` reported success; service healthy again                          |

Replace `hh:mm` with the times from your terminal session or the Kubernetes events (`kubectl get events -n retail`).

## Root cause
The deployment path accepted an image tag that had never been pushed to a registry. The update was applied directly with `kubectl set image` and nothing checked that the image existed before the rollout started. Kubernetes did what it was asked, so the rollout stalled on the missing image instead of failing early.

## What went well
- The rolling update strategy kept the previous pods running, so the bad image did not remove serving capacity.
- Failure was visible immediately in `kubectl get pods` as `ImagePullBackOff`.
- Rollback was a single command, and the deployment returned to its last good image.

## What went poorly / where we were lucky
- The change bypassed the Jenkins pipeline, so the Trivy scan and the ECR push checks did not run.
- We were lucky that the old pods were healthy. With `maxUnavailable` set higher, the same bad tag could have reduced capacity.
- Rollback depended on revision history existing. A fresh deployment with one revision would have had nothing to roll back to.

## Action items
| Action | Type (prevent/detect/mitigate) | Owner | Due |
|---|---|---|---|
| Deploy only through the Jenkins pipeline, not manual `kubectl set image` | prevent | Team | Before next release |
| Verify the image exists in ECR before `kubectl set image` (for example `aws ecr describe-images`) | prevent | Team | Before next release |
| Alert on pods stuck in `ImagePullBackOff` for more than 2 minutes (Prometheus rule) | detect | Team | Next sprint |
| Keep `FAIL_ON_CRITICAL` gate enabled in the pipeline | prevent | Team | Next sprint |

## Lessons learned
Rolling updates protect availability only while the old pods keep running, so a bad image is safe during a rolling update but can still block the release. Verify artifacts exist before rollout, and keep the deployment path through the pipeline so each release is checked the same way.
