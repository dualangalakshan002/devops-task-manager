#!/usr/bin/env bash
# Runs the Ansible playbook on the server through SSM, so no SSH is needed.
# The server clones the repo and runs the playbook against itself (ansible-pull).
# Usage: ./run-on-server.sh [branch]
set -euo pipefail

branch="${1:-main}"
repo_url="https://github.com/dualangalakshan002/devops-task-manager.git"

instance_id=$(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=taskmanager-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)
echo "Server: $instance_id"
echo "Branch: $branch"

install_ansible="command -v ansible-pull || (apt-get update -q && apt-get install -y -q ansible-core git)"
run_playbook="ansible-pull -U $repo_url -C $branch -i localhost, infra/ansible/server.yml"

command_id=$(aws ssm send-command \
  --instance-ids "$instance_id" \
  --document-name AWS-RunShellScript \
  --comment "ansible-pull $branch" \
  --parameters "{\"commands\":[\"$install_ansible\",\"$run_playbook\"]}" \
  --query 'Command.CommandId' --output text)
echo "Command: $command_id (this takes 1-3 minutes the first time)"

# the first run installs Docker, so poll instead of using the 100 second SSM waiter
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