#!/bin/bash
# Build cloud/soloher, push it to ECR and restart it on the box.
#   ./deploy.sh              # selling version (subscribe / gift buttons)
#   SALES_MODE=waitlist ./deploy.sh
set -euo pipefail
cd "$(dirname "$0")"

REGION=us-east-1
ECR_URL=$(terraform output -raw ecr_url)
INSTANCE_ID=$(terraform output -raw instance_id)
SITE_URL="$(terraform output -raw url)/"
APP_DIR=../../../../cloud/soloher

aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin "${ECR_URL%%/*}"

TAG=$(date +%Y%m%d%H%M%S)
docker build --platform linux/arm64 \
  --build-arg NEXT_PUBLIC_SALES_MODE="${SALES_MODE:-sell}" \
  --build-arg NEXT_PUBLIC_SITE_URL="$SITE_URL" \
  --build-arg NEXT_PUBLIC_GA_ID="${GA_ID:-}" \
  -t "$ECR_URL:$TAG" -t "$ECR_URL:latest" "$APP_DIR"
docker push "$ECR_URL:$TAG"
docker push "$ECR_URL:latest"

CMD_ID=$(aws ssm send-command --region $REGION --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript --parameters 'commands=["/opt/soloher/deploy.sh"]' \
  --query Command.CommandId --output text)
aws ssm wait command-executed --region $REGION --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" || true
aws ssm get-command-invocation --region $REGION --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
  --query '[Status,StandardErrorContent]' --output text
echo "Deployed $TAG -> $SITE_URL"
