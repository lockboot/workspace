#!/bin/bash
# Save the instance's console screenshots while it runs: run it next to ec2-run.sh (it waits for
# the instance id ec2-run.sh writes), one JPEG every INTERVAL seconds until the instance is gone
# or COUNT shots are taken. EC2's screenshot is the instance's virtual screen (UEFI's graphics
# console), independent of the serial console. Needs ec2:GetConsoleScreenshot (deploy role).
#
# usage: tools/cloudtest/ec2-screenshots.sh <name>        INTERVAL=15 COUNT=12
set -uo pipefail
N=${1:?usage: ec2-screenshots.sh <name>}
INTERVAL=${INTERVAL:-15}
COUNT=${COUNT:-12}
REGION=${DEPLOY_AWS_REGION:-ap-southeast-1}
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
C=cloudtest/$(cat cloudtest/CURRENT)
rm -f "$C/$N.id"
for _ in $(seq 120); do [ -s "$C/$N.id" ] && break; sleep 1; done
ID=$(tr -dc 'a-z0-9-' < "$C/$N.id" 2>/dev/null)
case "$ID" in i-*) ;; *) echo "screenshots: no instance id for $N" >&2; exit 1 ;; esac
START=$(date +%s)
for i in $(seq -w 1 "$COUNT"); do
    sleep "$INTERVAL"
    t=$(( $(date +%s) - START ))
    out="$C/$N.screen-$i-${t}s.jpg"
    make -s deploy-exec CMD="aws ec2 get-console-screenshot --region $REGION --instance-id $ID --wake-up --query ImageData --output text" 2>/dev/null \
        | grep -v '^WARNING' | base64 -d > "$out" 2>/dev/null
    if [ -s "$out" ]; then echo "screenshot $out"; else rm -f "$out"; echo "screenshot $i: none (instance gone?)"; break; fi
done
