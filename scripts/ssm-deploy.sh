#!/usr/bin/env bash
# Deploys an image tag to the server through SSM, no SSH needed.
# First ansible-pull prepares the server, then deploy.sh starts the containers.
# Needs DUCKDNS_TOKEN in the environment.
# Usage: ssm-deploy.sh <image-tag> <domain>
set -euo pipefail

tag="$1"
domain="$2"
repo_url="https://github.com/dualangalakshan002/devops-task-manager.git"

instance_id=$(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=taskmanager-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)
echo "Server: $instance_id"
echo "Image tag: $tag"

# the public IP changes after every apply or stop/start, so point the domain at it before deploying
ip=$(aws ec2 describe-instances --instance-ids "$instance_id" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
result=$(curl -fsS "https://www.duckdns.org/update?domains=${domain%.duckdns.org}&token=$DUCKDNS_TOKEN&ip=$ip")
if [ "$result" != "OK" ]; then
  echo "DuckDNS update failed: $result"
  exit 1
fi
echo "DNS: $domain -> $ip"

install_ansible="command -v ansible-pull || (apt-get update -q && apt-get install -y -q ansible-core git)"
prepare_server="ansible-pull -U $repo_url -C main -i localhost, infra/ansible/server.yml"
deploy="/opt/taskmanager/deploy.sh $tag $domain"

command_id=$(aws ssm send-command \
  --instance-ids "$instance_id" \
  --document-name AWS-RunShellScript \
  --comment "deploy $tag" \
  --parameters "{\"commands\":[\"$install_ansible\",\"$prepare_server\",\"$deploy\"]}" \
  --query 'Command.CommandId' --output text)
echo "Command: $command_id"

status="Pending"
while [ "$status" = "Pending" ] || [ "$status" = "InProgress" ]; do
  sleep 10
  status=$(aws ssm get-command-invocation --command-id "$command_id" --instance-id "$instance_id" \
    --query 'Status' --output text 2>/dev/null || echo "Pending")
  echo "Status: $status"
done

aws ssm get-command-invocation --command-id "$command_id" --instance-id "$instance_id" \
  --query '[StandardOutputContent, StandardErrorContent]' --output text

[ "$status" = "Success" ]