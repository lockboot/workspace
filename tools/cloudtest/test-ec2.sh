#!/bin/bash
# The release gate on EC2 (c6i.large, NitroTPM), one instance: launch and capture, terminate,
# check. Needs a run (ec2-setup.sh) and an open `make deploy-shell-aws`. One instance at a time,
# with the user's go-ahead (AGENTS.md "Cloud test runs").
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
./ec2-run.sh lb-ec2 c6i.large; rc=$?
./ec2-delete.sh lb-ec2
[ $rc -eq 0 ] || exit $rc
exec ./check-run.py lb-ec2 ../pcr-replay/platforms/ec2/ec2-c6i-large.replay.json
