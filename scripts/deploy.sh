#!/usr/bin/env bash
# Runs on the server. Starts one image tag of the app with HTTPS and checks that it is healthy.
# Usage: deploy.sh <image-tag> <domain>
set -euo pipefail

tag="$1"
domain="$2"
cd /opt/taskmanager

# keep the tag and domain in files, so later commands and the renew cron job use the same values
echo "IMAGE_TAG=$tag" > image.env
echo "$domain" > domain
compose="docker compose -f docker-compose.prod.yml --env-file .env --env-file image.env"

# nginx does not start without a certificate, so until we have a real one use a temporary self-signed one
live=letsencrypt/live/taskmanager
has_real_cert=true
if [ ! -f letsencrypt/renewal/taskmanager.conf ]; then
  has_real_cert=false
  mkdir -p "$live" certbot-www
  openssl req -x509 -nodes -newkey rsa:2048 -days 1 -subj "/CN=$domain" \
    -keyout "$live/privkey.pem" -out "$live/fullchain.pem"
  chown -R 101:101 letsencrypt
fi

$compose pull
$compose up -d --wait --remove-orphans
docker image prune -f

# certbot needs the folder empty, nginx keeps the temporary certificate in memory until the reload
if [ "$has_real_cert" = false ]; then
  rm -rf "$live"
fi
./renew-cert.sh

curl -fsS --resolve "$domain:443:127.0.0.1" "https://$domain/api/health"
echo
echo "Deployed $tag on https://$domain"