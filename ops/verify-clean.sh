#!/usr/bin/env bash
# Prints the state of every billable resource type. Screenshot this at the end of each session.
# Expected: everything empty (the S3 state bucket and lock table are the only things that remain).
R=us-east-1
echo "== EKS clusters ==";            aws eks list-clusters --region $R --output text
echo "== Running EC2 instances ==";   aws ec2 describe-instances --region $R --filters Name=instance-state-name,Values=running --query 'Reservations[].Instances[].[InstanceId,InstanceType,Tags[?Key==`Name`]|[0].Value]' --output text
echo "== Classic load balancers =="; aws elb describe-load-balancers --region $R --query 'LoadBalancerDescriptions[].LoadBalancerName' --output text
echo "== ALB/NLB ==";                aws elbv2 describe-load-balancers --region $R --query 'LoadBalancers[].LoadBalancerName' --output text
echo "== Unattached EBS volumes ==";  aws ec2 describe-volumes --region $R --filters Name=status,Values=available --query 'Volumes[].VolumeId' --output text
echo "== Elastic IPs ==";             aws ec2 describe-addresses --region $R --query 'Addresses[].PublicIp' --output text
echo "== NAT gateways ==";            aws ec2 describe-nat-gateways --region $R --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId' --output text
echo "== ShopOps VPCs ==";            aws ec2 describe-vpcs --region $R --filters Name=tag:Project,Values=shopops --query 'Vpcs[].VpcId' --output text
echo "== ECR repositories ==";        aws ecr describe-repositories --region $R --query 'repositories[].repositoryName' --output text
echo "== Lambda functions ==";        aws lambda list-functions --region $R --query 'Functions[].FunctionName' --output text
echo "== DynamoDB tables ==";         aws dynamodb list-tables --region $R --output text
echo "== S3 buckets ==";              aws s3 ls
