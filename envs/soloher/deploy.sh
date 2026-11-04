#!/bin/bash
# Build cloud/soloher, push it to ECR and roll the ECS service.
#   ./deploy.sh              # selling version (subscribe / gift buttons)
#   SALES_MODE=waitlist ./deploy.sh
set -euo pipefail
cd "$(dirname "$0")"

REGION=us-east-1
ECR_URL=$(terraform output -raw ecr_url)
CLUSTER=$(terraform output -raw ecs_cluster)
SERVICE=$(terraform output -raw ecs_service)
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

aws ecs update-service --region $REGION --cluster "$CLUSTER" --service "$SERVICE" --force-new-deployment --query service.status --output text
aws ecs wait services-stable --region $REGION --cluster "$CLUSTER" --services "$SERVICE"
echo "Deployed $TAG -> $SITE_URL"
