#!/usr/bin/env bash
# Runs on the server. Gets the Let's Encrypt certificate the first time, renews it when it has
# less than 30 days left, then reloads nginx. deploy.sh calls it, and cron runs it every day.
set -euo pipefail

cd /opt/taskmanager
domain=$(cat domain)

docker run --rm \
  -v /opt/taskmanager/letsencrypt:/etc/letsencrypt \
  -v /opt/taskmanager/certbot-www:/var/www/certbot \
  certbot/certbot certonly --webroot -w /var/www/certbot \
  -d "$domain" --cert-name taskmanager --keep-until-expiring \
  --agree-tos --register-unsafely-without-email --non-interactive

# certbot writes the files as root, nginx runs as user 101
chown -R 101:101 letsencrypt

docker compose -f docker-compose.prod.yml --env-file .env --env-file image.env exec -T web nginx -s reload