#!/bin/bash
# Build SoloHer's own site from their repo (github.com/keephopealive/soloher, client/), push it to ECR
# and roll the ECS service. Container setup (nginx, proxy to soloher.pages.dev) is in ./upstream.
#   ./deploy.sh                    # their master branch
#   REF=some-branch ./deploy.sh    # a branch, tag or commit of their repo
#   BUILD_ONLY=1 ./deploy.sh       # build the image locally (soloher-upstream:local), no push/deploy
# (Before 2026-12-30 this deployed LiquorPilot's Next.js port in cloud/soloher; see git history.)
set -euo pipefail
cd "$(dirname "$0")"

REGION=us-east-1
REPO=https://github.com/keephopealive/soloher.git
REF=${REF:-master}

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$REF"
COMMIT=$(git -C "$WORK/src" rev-parse --short HEAD)
echo "Building keephopealive/soloher $REF ($COMMIT)"

CTX="$WORK/src/client"
mkdir "$CTX/_lp"
cp upstream/nginx.conf.template upstream/pages-proxy.inc "$CTX/_lp/"
cp upstream/dockerignore "$CTX/.dockerignore"

if [ -n "${BUILD_ONLY:-}" ]; then
  docker build --platform linux/arm64 -f upstream/Dockerfile -t soloher-upstream:local "$CTX"
  exit 0
fi

ECR_URL=$(terraform output -raw ecr_url)
CLUSTER=$(terraform output -raw ecs_cluster)
SERVICE=$(terraform output -raw ecs_service)
SITE_URL="$(terraform output -raw url)/"

aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin "${ECR_URL%%/*}"

TAG=$(date +%Y%m%d%H%M%S)-$COMMIT
docker build --platform linux/arm64 -f upstream/Dockerfile -t "$ECR_URL:$TAG" -t "$ECR_URL:latest" "$CTX"
docker push "$ECR_URL:$TAG"
docker push "$ECR_URL:latest"

aws ecs update-service --region $REGION --cluster "$CLUSTER" --service "$SERVICE" --force-new-deployment --query service.status --output text
aws ecs wait services-stable --region $REGION --cluster "$CLUSTER" --services "$SERVICE"
echo "Deployed $TAG -> $SITE_URL"
