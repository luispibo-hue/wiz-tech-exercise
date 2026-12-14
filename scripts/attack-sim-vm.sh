#!/usr/bin/env bash
# Simulated attacker on the MongoDB VM: what can a stolen SSH session do in the cloud?
# Everything is a dry run or a read; nothing is created or changed.
#
# Run from your laptop:
#   ssh -i ~/.ssh/wiz-exercise ubuntu@<vm-public-ip> 'PROJECT=wizex bash -s' < scripts/attack-sim-vm.sh
set -uo pipefail
PROJECT="${PROJECT:-wizex}"

TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
md() { curl -s -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }
REGION=$(md placement/region)
AMI=$(md ami-id)
MAC=$(md mac)
SUBNET=$(md "network/interfaces/macs/$MAC/subnet-id")

step() { printf '\n==== %s\n' "$1"; }
# Keep the denial reason, drop AWS's long troubleshooting link and encoded blob so it reads on a shared screen.
clean() { tail -1 | sed -E 's/ Go to https.*//; s/ Encoded authorization failure message.*//'; }

step "1. Credentials come free from the instance role (IMDSv2)"
aws sts get-caller-identity --region "$REGION"

step "2. WEAKNESS: this VM can launch more VMs (dry run, nothing is created)"
aws ec2 run-instances --dry-run --region "$REGION" --image-id "$AMI" \
  --instance-type t3.micro --subnet-id "$SUBNET" 2>&1 | tail -1

step "3. WEAKNESS: it can map the whole network"
aws ec2 describe-security-groups --region "$REGION" \
  --query 'SecurityGroups[].{name:GroupName,id:GroupId}' --output table | head -20

step "4. GUARDRAIL: deleting VPC flow logs (covering tracks) is blocked by the permissions boundary"
FLOW_LOG=$(aws ec2 describe-flow-logs --region "$REGION" --query 'FlowLogs[0].FlowLogId' --output text)
aws ec2 delete-flow-logs --dry-run --region "$REGION" --flow-log-ids "$FLOW_LOG" 2>&1 | clean

# Two locks here: the role was never granted CloudTrail, and the boundary denies it as well.
# AWS names only one denying policy type per error, so this one reads "no identity-based policy allows".
step "5. GUARDRAIL: stopping CloudTrail is blocked (the role never had it, and the boundary denies it too)"
aws cloudtrail stop-logging --region "$REGION" --name "${PROJECT}-trail" 2>&1 | clean

step "6. GUARDRAIL: creating an IAM backdoor user is blocked"
aws iam create-user --user-name backdoor-demo 2>&1 | clean

printf '\nDone. Steps 2-3 show the blast radius; steps 4-6 show the guardrails containing it.\n'
