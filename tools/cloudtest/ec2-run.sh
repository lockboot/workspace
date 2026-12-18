#!/bin/bash
# One EC2 test instance for the current run (cloudtest/CURRENT): spot, terminating when the guest
# powers off, with a client-side cap (EC2 has no --max-run-duration): an instance still running
# at CAP minutes is terminated. Captures the console over the EC2 Serial Console (ec2-serial.sh,
# live and complete from a few seconds into the first boot) and summarizes each boot.
#
# One instance at a time, and only with the user's go-ahead (AGENTS.md "Cloud test runs"). The
# instance terminates itself at power-off; ec2-delete.sh makes sure, as its own step.
#
# usage: tools/cloudtest/ec2-run.sh <name> [instance-type]     (default c6i.large)
# CAP=<minutes> (default 3, 5 at most). ROOT_SIZE=<GiB> sizes the root volume (launch.sh
# --root-size; default the AMI's 1 GiB).
set -euo pipefail
[ $# -ge 1 ] || { sed -n '2,/^set -euo/p' "$0" | grep '^#' >&2; exit 2; }
N=$1 IT=${2:-c6i.large}
CAP=${CAP:-3}
[ "$CAP" -le 5 ] || { echo "CAP is 5 minutes at most" >&2; exit 2; }
REGION=${DEPLOY_AWS_REGION:-ap-southeast-1}
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
C=cloudtest/$(cat cloudtest/CURRENT)
AMI=$(cat "$C/image-x86_64.txt")
U=$C/chain/user-data.json

rm -f "$C/$N.console.log" "$C/$N.console.log.ssh-err"
echo "launch $N ($IT, $AMI), cap ${CAP}m, at $(date +%T)"
ID=$(make -s deploy-exec CMD="stage0/tools/publish/ec2/launch.sh --spot --region $REGION --instance-type $IT --name $N ${ROOT_SIZE:+--root-size $ROOT_SIZE} --manifest $C/teardown.txt $AMI $U 2>$C/$N.launch.log" | tr -dc 'a-z0-9-')
case "$ID" in i-*) ;; *) echo "error: no instance id (see $C/$N.launch.log)" >&2; exit 1 ;; esac
echo "$ID" > "$C/$N.id"
echo "instance $ID"

# ec2-serial.sh ends itself once the instance is gone (terminating it at the cap). The host-side
# timeout only bounds this side: stopping it would not stop the in-container script.
# If it fails, nothing is watching the instance: terminate it now.
timeout $(( CAP * 60 + 90 )) make -s deploy-exec \
    CMD="tools/cloudtest/ec2-serial.sh $ID $REGION $CAP $C/$N.console.log" || {
    echo "error: ec2-serial.sh failed; terminating $ID" >&2
    make -s deploy-exec CMD="aws ec2 terminate-instances --region $REGION --instance-ids $ID --output text >/dev/null"
}
[ -f "$C/$N.console.log" ] || : > "$C/$N.console.log"
echo "console: $C/$N.console.log"
python3 -I - "$C/$N.console.log" <<'PY'
import re, sys
t = re.sub(r"\x1b\[[0-9;=]*[A-Za-z]", "", open(sys.argv[1], encoding="latin1").read().replace("\r", ""))
boots = t.split("stage0: version:")[1:]
print("boots: %d" % len(boots))
KEYS = ('GPT rewritten', 'data_reinit', 'stage1: boot disk', 'stage1: exec stage2', 'boot 1:',
        '[persist]', '[integrity]', '[resize]', '[attest]', 'PIVOT_TEST=')
for i, b in enumerate(boots, 1):
    print('-- boot %d: %s' % (i, 'payload ran' if '=== pivot-init' in b else 'no payload'))
    for l in b.split('\n'):
        if any(k in l for k in KEYS):
            print('   ' + l.strip()[:160])
PY
echo "next: tools/cloudtest/ec2-delete.sh $N"
