# Live demo cheat sheet

Set these once in your terminal before the call (values from `terraform output`):

```bash
export AWS_REGION=us-east-1
export VM_IP=$(cd terraform && terraform output -raw mongo_public_ip)
export BUCKET=$(cd terraform && terraform output -raw backup_bucket)
aws eks update-kubeconfig --name wizex-eks --region $AWS_REGION
export APP_URL=http://$(kubectl -n tasky get ingress tasky -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
```

## 1. It works (requirements)

| Prove | Command |
|---|---|
| kubectl works, nodes are private (no external IP) | `kubectl get nodes -o wide` |
| App is running | `kubectl -n tasky get deploy,pods,svc,ingress` |
| Ingress created an AWS load balancer | `kubectl -n tasky describe ingress tasky`, then show it in EC2 > Load Balancers |
| MongoDB comes from an env var set in Kubernetes | `kubectl -n tasky get deploy tasky -o jsonpath='{.spec.template.spec.containers[0].env}' \| jq` |
| wizexercise.txt is in the running container | `kubectl -n tasky exec deploy/tasky -- cat /app/wizexercise.txt` |
| How it got there | Show `app/Dockerfile` (the COPY line) and the "Prove wizexercise.txt" step in the app pipeline run |
| Web app works | Open `$APP_URL`, sign up, add two todos |
| Data is in the database | `ssh -i ~/.ssh/wiz-exercise ubuntu@$VM_IP`, then `mongosh -u admin -p --authenticationDatabase admin`, then `use go-mongodb` and `db.todos.find()` |
| Database requires authentication | On the VM: `mongosh --eval 'db.getSiblingDB("go-mongodb").todos.find()'` fails with "requires authentication" |
| Database is reachable only from Kubernetes | From your laptop: `nc -vz -w 5 $VM_IP 27017` times out (while `nc -vz $VM_IP 22` connects) |
| Outdated OS and database | On the VM: `lsb_release -a` and `mongod --version` |
| Daily backups | On the VM: `cat /etc/cron.d/mongo-backup` and `tail /var/log/mongo-backup.log`; run `sudo /usr/local/bin/mongo-backup.sh` for a fresh one |
| Bucket is public | Open `https://$BUCKET.s3.amazonaws.com/` in a private browser window, or `aws s3 ls s3://$BUCKET/backups/ --no-sign-request` |

## 2. Why it matters (weaknesses and attack path)

| Show | Command |
|---|---|
| Anyone can download the database | `aws s3 cp s3://$BUCKET/backups/<file> . --no-sign-request`, then `zcat <file> \| strings \| grep -i '@'` (user emails) |
| App pod is cluster-admin | `kubectl auth can-i '*' '*' --as=system:serviceaccount:tasky:tasky` returns `yes` |
| From the pod, read every secret in the cluster | `kubectl auth can-i get secrets -A --as=system:serviceaccount:tasky:tasky` |
| App leaks its DB password to logs | `kubectl -n tasky logs deploy/tasky \| grep "Connected to MONGO"` (blur it on screen) |
| VM role can create VMs, guardrails hold | `ssh -i ~/.ssh/wiz-exercise ubuntu@$VM_IP 'PROJECT=wizex bash -s' < scripts/attack-sim-vm.sh` |

## 3. Controls that caught it

| Control | Where to show it |
|---|---|
| Pipeline scans | GitHub > Actions: Checkov step (IaC) and Trivy step (image). Security tab if the repo is public |
| Branch protection and approvals | GitHub > Settings > Branches and Environments > production |
| CloudTrail (audit) | CloudTrail > Event history, filter on `PutBucketPolicy` or `CreateClusterRoleBinding`-related EKS calls |
| EKS audit logs | CloudWatch > Log groups > `/aws/eks/wizex-eks/cluster` |
| AWS Config (detective) | Config > Rules: public bucket, open SSH, public IP and public EKS endpoint are NON_COMPLIANT |
| GuardDuty (detective) | GuardDuty > Findings: public bucket policy, SSH probes or brute force on the VM |
| Preventative | EC2 > Settings > EBS encryption (on) and IMDS defaults (v2 required); IAM > Roles > wizex-mongo-vm > Permissions boundary |
