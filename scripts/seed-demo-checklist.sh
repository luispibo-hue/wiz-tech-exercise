#!/usr/bin/env bash
# Seeds (or resets) the live-demo checklist in tasky: one to-do per requirement in the
# Wiz Technical Exercise V4 brief, in the brief's order, all pending. Re-run it before each
# rehearsal to untick everything. Each tick in the demo is a real write to MongoDB.
#
# Usage:
#   APP_URL=http://<alb-hostname> DEMO_PASSWORD='<choose one>' ./scripts/seed-demo-checklist.sh
# Optional: DEMO_EMAIL (default luis@demo.local), DEMO_NAME (default Luis)
set -euo pipefail

: "${APP_URL:?set APP_URL to the app address, e.g. http://k8s-tasky-....elb.amazonaws.com}"
: "${DEMO_PASSWORD:?set DEMO_PASSWORD for the demo account}"
DEMO_EMAIL="${DEMO_EMAIL:-luis@demo.local}"
DEMO_NAME="${DEMO_NAME:-Luis}"
APP_URL="${APP_URL%/}"

JAR=$(mktemp)
trap 'rm -f "$JAR"' EXIT

post() { curl -s -o /dev/null -w '%{http_code}' -c "$JAR" -b "$JAR" -H 'Content-Type: application/json' -d "$2" "$APP_URL$1"; }

# Log in; create the account the first time
code=$(post /login "{\"email\":\"$DEMO_EMAIL\",\"password\":\"$DEMO_PASSWORD\"}")
if [ "$code" != "200" ]; then
  code=$(post /signup "{\"username\":\"$DEMO_NAME\",\"email\":\"$DEMO_EMAIL\",\"password\":\"$DEMO_PASSWORD\"}")
  [ "$code" = "200" ] || { echo "Could not log in or sign up as $DEMO_EMAIL (HTTP $code)"; exit 1; }
  echo "Created demo account $DEMO_EMAIL"
fi
USER_ID=$(awk '$6 == "userID" {print $7}' "$JAR")
[ -n "$USER_ID" ] || { echo "No userID cookie returned"; exit 1; }

# Start clean, then add the checklist in order
curl -s -o /dev/null -b "$JAR" -X DELETE "$APP_URL/todos/$USER_ID"
while IFS= read -r item; do
  [ -n "$item" ] || continue
  code=$(post "/todo/$USER_ID" "{\"name\":\"$item\",\"status\":\"pending\"}")
  printf '%s  %s\n' "$code" "$item"
done <<'EOF'
01 VM runs Linux that is 1+ year outdated
02 SSH is exposed to the public internet
03 VM role is overly permissive (can create VMs)
04 MongoDB is 1+ year outdated
05 MongoDB: Kubernetes-only access, auth required
06 Daily automated backups to S3
07 Bucket allows public read and public listing
08 App container image rebuilt, uses MongoDB
09 EKS cluster in a private subnet
10 MongoDB URI set by a Kubernetes env var
11 wizexercise.txt in the running container
12 App has a cluster-wide admin role
13 Exposed via Kubernetes ingress and AWS load balancer
14 kubectl demonstrated
15 Web app works and the data is in MongoDB
16 Code and config pushed to GitHub
17 IaC pipeline deploys the infrastructure
18 App pipeline builds, pushes and deploys to EKS
19 Repo security plus IaC and image scans before deploy
20 Simulated attack vs the controls
21 Control plane audit logging
22 Preventative cloud control
23 Detective cloud control
EOF

echo "Checklist ready for $DEMO_EMAIL. Log in at $APP_URL"
