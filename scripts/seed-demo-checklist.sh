#!/usr/bin/env bash
# Seeds (or resets) the live-demo checklist in tasky: one to-do per requirement in the
# Wiz Technical Exercise V4 brief, in the brief's order, all pending, with an unnumbered
# SECTION line where each of the brief's four sections starts. Re-run it before each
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
SECTION: Virtual Machine with Mongo Database Server
01 VM runs Linux that is 1+ year outdated
02 SSH is exposed to the public internet
03 VM role is overly permissive (can create VMs)
04 MongoDB is 1+ year outdated
05 MongoDB: Kubernetes-only access, auth required
06 Daily automated backups to S3
07 Bucket allows public read and public listing
SECTION: Web Application on Kubernetes
08 EKS cluster in a private subnet
09 MongoDB URI set by a Kubernetes env var
10 wizexercise.txt in the running container
11 How wizexercise.txt got into the image
12 App has a cluster-wide admin role
13 Exposed via Kubernetes ingress and AWS load balancer
14 kubectl demonstrated
15 Web app works and the data is in MongoDB
SECTION: Dev(Sec)Ops
16 VCS/SCM: You must push your code & config to a VCS/SCM of your choice (GitHub, GitLab, ADO, etc.)
17 CI/CD Pipelines: One CI/CD pipeline to securely deploy this exercise as Infrastructure-as-Code (IaC)
18 CI/CD Pipelines: One CI/CD pipeline to build & push the application as a container to a registry and trigger a Kubernetes deployment of the container image.
19 Pipeline Security: You must implement security controls in your VCS platform both for the repository as well as scanning the IaC code + Container Image prior to deployment.
20 Optional Simulation: You may run a simulated attack or behaviors in the cloud environment and pipelines to showcase the efficacy of your preventative and detective security controls.
SECTION: Cloud Native Security
21 You must configure control plane audit logging for your CSP environment
22 You must implement at least one preventative cloud control
23 You should implement at least one detective cloud control
24 You must demonstrate these tools and their impact
25 Optional In addition to the above, you can implement & demonstrate security in the CI/CD phases
EOF

echo "Checklist ready for $DEMO_EMAIL. Log in at $APP_URL"
