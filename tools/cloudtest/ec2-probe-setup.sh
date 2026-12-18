#!/bin/bash
# Start an EC2 stage0 PROBE run: register the stage0 AMI and serve stage0's test payload as the
# _stage1 payload. The payload prints every PCR and the firmware's TCG event log on the console:
# the capture a platform file is generated from (stage0/platforms/ec2/from-capture.py). The run
# has the same layout as ec2-setup.sh's, so ec2-run.sh launches it: one instance per type.
#
# Creates cloud resources: run it only with the user's go-ahead (AGENTS.md "Cloud test runs").
# Needs an open deploy shell (`make deploy-shell-aws`) and `make -C stage0 build-x86_64`
# (boot.disk + payload.efi). Do not run a stage0 make target between this and the end of the run:
# it re-mints the Secure Boot keys the AMI is built from. The payload keeps its ~60 s
# console-flush hold (no --nosleep), so a probe boot takes ~2.5 min.
#
# Then, per instance type:
#   tools/cloudtest/ec2-run.sh probe-<type> <type>; tools/cloudtest/ec2-delete.sh probe-<type>
#   stage0/platforms/ec2/from-capture.py cloudtest/<run>/probe-<type>.console.log \
#       --name "ec2 <type>" --out <file>.replay.json
#
# usage: tools/cloudtest/ec2-probe-setup.sh        CLOUDTEST_SCHEME=https to serve over TLS
set -euo pipefail
die() { echo "error: $*" >&2; exit 1; }

ARCH=x86_64
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
REGION=${DEPLOY_AWS_REGION:-ap-southeast-1}
BUCKET=${CLOUDTEST_S3_BUCKET:-lockboot-$REGION}
SCHEME=${CLOUDTEST_SCHEME:-http}
S0=stage0/build/$ARCH
for f in boot.disk efi-vars.aws payload.efi stage0.replay.json os-release; do
    [ -e "$S0/$f" ] || die "missing $S0/$f (make -C stage0 build-$ARCH)"
done
dx() { make -s deploy-exec CMD="$1" 2>&1 | grep -v '^WARNING' || true; }

R=$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n')
C=cloudtest/$R
mkdir -p "$C/chain/$ARCH"
echo "$R" > cloudtest/CURRENT
: > "$C/teardown.txt"
cp "$S0/payload.efi" "$C/chain/$ARCH/payload.efi"
{
    echo "probe run $R, $(date -u +%Y-%m-%dT%H:%M:%SZ), $ARCH, $SCHEME, ec2 $REGION"
    echo "stage0 $(git -C stage0 rev-parse --abbrev-ref HEAD) $(git -C stage0 rev-parse --short HEAD)$(git -C stage0 diff --quiet HEAD || echo ' +uncommitted')"
    grep '^BUILD_ID=' "$S0/os-release"
    sha256sum "$S0/payload.efi"
} > "$C/README.txt"

URL=$SCHEME://$BUCKET.s3.$REGION.amazonaws.com/test/$R/chain/$ARCH/payload.efi
PIN=$(sha256sum "$S0/payload.efi" | cut -d' ' -f1)
printf '{ "_stage1": { "%s": { "payload": { "url": "%s", "sha256": "%s" } } } }\n' \
    "$ARCH" "$URL" "$PIN" > "$C/chain/user-data.json"

S3=s3://$BUCKET/test/$R/chain/$ARCH/payload.efi
dx "aws s3 cp $C/chain/$ARCH/payload.efi $S3 --acl public-read --only-show-errors && echo uploaded $S3"
echo "aws s3object $REGION $S3" >> "$C/teardown.txt"
[ "$(curl -sf "$URL" | sha256sum | cut -d' ' -f1)" = "$PIN" ] || die "$URL does not serve the pinned bytes"
echo "served and pinned: payload ${PIN:0:16}"

# create.sh reuses an AMI already registered from this stage0 build (and then records nothing).
dx "cd stage0 && tools/publish/ec2/create.sh --private --region $REGION --manifest ../$C/teardown.txt $ARCH 2>../$C/create-$ARCH.err > ../$C/image-$ARCH.txt; echo create.sh rc=\$?"
[ -s "$C/image-$ARCH.txt" ] || die "no AMI (see $C/create-$ARCH.err)"
echo "probe run $R: AMI $(cat "$C/image-$ARCH.txt")"
echo "teardown: $C/teardown.txt"
