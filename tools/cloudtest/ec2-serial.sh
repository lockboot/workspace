#!/bin/bash
# Inside the deploy container (make deploy-exec): stream one instance's serial console over the
# EC2 Serial Console to a file until the instance is gone, terminating it if it is still running
# at the cap. ec2-run.sh calls this; it is not run by hand.
#
# The EC2 Serial Console is live and complete from the moment it connects, unlike
# get-console-output (the newest 64 KB, updated in bursts, gone at termination). It connects once
# the instance is running, a few seconds into the first boot. Needs serial console access enabled
# on the account (root: aws ec2 enable-serial-console-access) and
# ec2-instance-connect:SendSerialConsoleSSHPublicKey on the role (tools/deploy/aws-iam.sh).
#
# The SSH key is made per run in the container's tmpfs $HOME. The endpoint's host key is accepted
# on first use: the stream is console text, and the evidence in it (the attestation) is verified
# on its own by check-run.py.
#
# usage: tools/cloudtest/ec2-serial.sh <instance-id> <region> <cap-minutes> <out-file>
set -uo pipefail
[ $# -eq 4 ] || { echo "usage: $0 <instance-id> <region> <cap-minutes> <out-file>" >&2; exit 2; }
ID=$1 REGION=$2 CAP=$3 OUT=$4
state() { aws ec2 describe-instances --region "$REGION" --instance-ids "$ID" \
    --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null || echo unknown; }

K=$HOME/serial-$ID
# The container runs as the host uid, which has no /etc/passwd entry, and ssh will not run
# without one: give ssh and ssh-keygen theirs through nss_wrapper, in the tmpfs $HOME.
printf 'deploy:x:%s:%s::%s:/bin/bash\n' "$(id -u)" "$(id -g)" "$HOME" > "$HOME/.passwd"
printf 'deploy:x:%s:\n' "$(id -g)" > "$HOME/.group"
export LD_PRELOAD=libnss_wrapper.so NSS_WRAPPER_PASSWD=$HOME/.passwd NSS_WRAPPER_GROUP=$HOME/.group
rm -f "$K" "$K.pub"
ssh-keygen -q -t ed25519 -N '' -f "$K" || exit 1
START=$SECONDS

# The key push needs a running instance, and the key is good for 60 s.
while :; do
    s=$(state)
    case "$s" in
        running) break ;;
        pending) sleep 1 ;;
        *) echo "ec2-serial: instance $ID is $s before it ran" >&2; exit 1 ;;
    esac
done
aws ec2-instance-connect send-serial-console-ssh-public-key --region "$REGION" \
    --instance-id "$ID" --serial-port 0 --ssh-public-key "file://$K.pub" --output text >/dev/null \
    || { echo "ec2-serial: key push refused (serial console access, or the role's permission);" \
              "terminating $ID, which has no console to capture" >&2
         aws ec2 terminate-instances --region "$REGION" --instance-ids "$ID" --output text >/dev/null
         exit 1; }
echo "ec2-serial: connected $(( SECONDS - START ))s after launch" >&2

# -tt: the serial console wants a terminal. Its stdin is a FIFO held open by fd 9, so the session
# does not see EOF.
rm -f "$K.in"; mkfifo "$K.in"
exec 9<>"$K.in"     # read-write: opening it never blocks, whether or not ssh is still there
ssh -tt -i "$K" -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile="$HOME/serial-known_hosts" -o ServerAliveInterval=10 \
    "$ID.port0@serial-console.ec2-instance-connect.$REGION.aws" < "$K.in" > "$OUT" 2>"$OUT.ssh-err" &
SSH=$!

# Follow the instance, not the session: the cap must hold even if the session drops.
capped=0 dropped=0
while :; do
    s=$(state)
    case "$s" in
        shutting-down|terminated|stopping|stopped) sleep 5; break ;;
    esac
    if [ $dropped = 0 ] && ! kill -0 "$SSH" 2>/dev/null; then
        echo "ec2-serial: the serial console session ended while the instance is $s (see $OUT.ssh-err)" >&2
        dropped=1
    fi
    if [ $capped = 0 ] && [ $(( SECONDS - START )) -ge $(( CAP * 60 )) ]; then
        echo "ec2-serial: cap of ${CAP}m reached, terminating $ID" >&2
        aws ec2 terminate-instances --region "$REGION" --instance-ids "$ID" --output text >/dev/null
        capped=1
    fi
    sleep 3
done
exec 9>&-
kill "$SSH" 2>/dev/null; wait "$SSH" 2>/dev/null
rm -f "$K" "$K.pub" "$K.in"
echo "ec2-serial: instance $(state) after $(( SECONDS - START ))s, $(stat -c%s "$OUT") bytes$([ $capped = 1 ] && echo ', CAP REACHED')" >&2
