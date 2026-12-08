#!/usr/bin/env bash
# Runs a bash script on the EC2 instance through SSM Run Command, waits for it
# to finish, prints its output, and exits non-zero unless it succeeded.
#
# Usage: ssm-run.sh "<comment>" < script
# Needs: INSTANCE_ID, and AWS credentials + AWS_REGION in the environment.
#
# SSM Run Command: the SSM agent on the VM keeps an outbound HTTPS connection
# to AWS and runs the commands we send. No inbound port is opened, and SSH
# stays restricted to the operator's IP.
set -euo pipefail

comment="$1"
script="$(cat)"

# The script runs under bash (set -o pipefail is not available in sh).
params=$(jq -n --arg s "$script" '{commands: ["bash -c \($s | @sh)"], executionTimeout: ["600"]}')

command_id=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript \
  --comment "$comment" \
  --parameters "$params" \
  --query Command.CommandId --output text)
echo "SSM command: $command_id"

# Poll until the command finishes (up to 10 minutes).
for _ in $(seq 1 120); do
  sleep 5
  status=$(aws ssm get-command-invocation --command-id "$command_id" \
    --instance-id "$INSTANCE_ID" --query Status --output text 2>/dev/null || echo Pending)
  case "$status" in Pending|InProgress|Delayed) continue ;; *) break ;; esac
done

echo "----- output from the VM -----"
aws ssm get-command-invocation --command-id "$command_id" --instance-id "$INSTANCE_ID" \
  --query StandardOutputContent --output text
echo "----- errors from the VM -----"
aws ssm get-command-invocation --command-id "$command_id" --instance-id "$INSTANCE_ID" \
  --query StandardErrorContent --output text
echo "status: $status"
test "$status" = "Success"
