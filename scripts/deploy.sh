#!/usr/bin/env bash
# Runs on the server. Starts one image tag of the app and checks that it is healthy.
# Usage: deploy.sh <image-tag>
set -euo pipefail

tag="$1"
cd /opt/taskmanager

# keep the tag in a file, so later compose commands use the same version
echo "IMAGE_TAG=$tag" > image.env
compose="docker compose -f docker-compose.prod.yml --env-file .env --env-file image.env"

$compose pull
$compose up -d --wait --remove-orphans
docker image prune -f

curl -fsS http://localhost/api/health
echo
echo "Deployed $tag"