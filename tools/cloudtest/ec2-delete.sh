#!/bin/bash
# Make sure one test instance is terminated (it terminates itself when the guest powers off) and
# list what is still running. Run it as soon as ec2-run.sh returns, as its own announced step
# (AGENTS.md "Cloud test runs").
# usage: tools/cloudtest/ec2-delete.sh <name>
set -euo pipefail
[ $# -eq 1 ] || { echo "usage: $0 <name>" >&2; exit 2; }
REGION=${DEPLOY_AWS_REGION:-ap-southeast-1}
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
C=cloudtest/$(cat cloudtest/CURRENT)
ID=$(cat "$C/$1.id")
make -s deploy-exec CMD="aws ec2 terminate-instances --region $REGION --instance-ids $ID --query 'TerminatingInstances[0].CurrentState.Name' --output text; echo \"not terminated: \$(aws ec2 describe-instances --region $REGION --filters Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down --query 'Reservations[].Instances[].InstanceId' --output text)\""
