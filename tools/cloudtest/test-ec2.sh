#!/bin/bash
# The release gate on EC2 (NitroTPM), one instance: launch and capture, terminate, check. Needs a
# run (ec2-setup.sh) and an open `make deploy-shell-aws`. One instance at a time, with the user's
# go-ahead (AGENTS.md "Cloud test runs").
#
# usage: tools/cloudtest/test-ec2.sh [instance-type] [platform.replay.json]
#   default c6i.large against stage0/platforms/ec2/ec2-x86_64-nitro456.replay.json (x86_64 Nitro
#   v4+ without local NVMe). Checking another type against it answers whether that type measures
#   the same.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
IT=${1:-c6i.large}
PLATFORM=${2:-../../stage0/platforms/ec2/ec2-x86_64-nitro456.replay.json}
N=lb-${IT%%.*}
./ec2-run.sh "$N" "$IT"; rc=$?
./ec2-delete.sh "$N"
[ $rc -eq 0 ] || exit $rc
exec ./check-run.py "$N" "$PLATFORM"
