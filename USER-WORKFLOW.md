# User workflow (working document)

What an upstream user does to take an existing container through Lock.Boot: test it locally
through stage0 -> stage1 -> stage2, deploy it on EC2 or GCP, and verify what booted. Written from
the user's side, using only what the releases publish. It records the current path, where it
hurts, and the ideas for fixing it; refine it as things land. Resolved pain points are removed
(git history has them), like `WIP-RELEASE-TODO.md`.

## The path today

### 1. Package

```
docker export "$(docker create myapp)" \
  | docker run --rm -i ghcr.io/lockboot/stage2-erofs-builder@sha256:<stage2 release notes> \
      --arch x86_64 - - > stage2
```

The builder packs the rootfs with `mkfs.erofs --tar` (ownership, setuid, xattrs and device nodes
from the archive; lockboot/stage2#6) and appends it to the release's loader.

### 2. Test locally

1. Download and verify `stage0-<arch>.zip` (`boot.disk`, `efi-vars.ovmf`) and `uki-<arch>.zip`
   (`linux.efi`) from the stage0 and stage1 releases.
2. User-data: `lockboot-deploy create --arch <arch> --uki linux.efi --stage2 stage2
   --base-url http://10.0.2.1:8000 --out deploy`. `create` merges into an existing
   `deploy/user-data.json`, so the user's own config keys can be written there first.
3. Grow the disk (`truncate -s +<N>G boot.disk`): stage2 makes p2 (runtime) and p3 (`/data`) from
   the free space. On the first payload boot the loader rewrites the GPT so p3 fills the device
   and reboots; `/data` (ext4 on dm-crypt) is then grown online to fill p3. The size is the
   disk's; nothing else sets it.
4. Boot under the stage0 harness (`ghcr.io/lockboot/stage0-harness@sha256:<stage0 release notes>`,
   `qemu-test.sh`): `--privileged`, `/dev/kvm`, `YES_INSIDE_DOCKER_DO_DANGEROUS_IPTABLES=1`,
   `--boot-disk boot.disk --user-data deploy/user-data.json --serve-dir deploy`.

### 3. Deploy

Both clouds: point `_stage1` at the stage1 release's `linux-<arch>.efi` (stage0 fetches it over
HTTPS, following GitHub's redirect) or upload it to any http(s) host, host `stage2` the same way,
and pass `deploy/user-data.json` as the instance's user-data.

- **EC2:** the public AMI by ID from the stage0 release notes, any Nitro type (x86_64), a root
  volume sized for `/data`.
- **GCP:** the public image (`--image-project=lockboot`, image family), a Confidential VM with
  the flags stage0's `tools/publish/gcp/launch-instance.sh` sets: `--confidential-compute-type`,
  `--maintenance-policy=TERMINATE`, Shielded Secure Boot and vTPM, `--min-cpu-platform` for
  SEV-SNP, `--no-service-account --no-scopes`, `serial-port-enable`, user-data from file.

### 4. Verify

The workload reads stage1's attestation (and stage2's) from `/run/lockboot/` and makes it
available. A verifier runs `vaportpm-verify` on it, then `pcr-replay.py` over the platform file
(stage0 release), `stage0.replay.json`, `stage1.replay.json`, `stage1-exec.replay.json` (input
`stage2` = sha256 of the payload) and `stage2.replay.json` (input `config`).

## Pain points

Ranked; the first ones block the story outright.

1. **No `/init`.** `docker export` drops the image config (`ENTRYPOINT`, `CMD`, `ENV`, `WORKDIR`,
   `USER`), and stage2 execs `/init` with the config on stdin. Every user writes a PID 1 for
   their image (entrypoint, environment, reaping, signals, shutdown). The stage3 supervisor
   (stage2 `CONTAINERS.md`) or a documented wrapper pattern would close it.
2. **Verification needs the dev workspace.** `pcr-replay.py` is not released; the chain of replay
   files and inputs is assembled by hand; there is no convention for getting the attestation out
   of the instance, and no verifier-nonce (fresh) quote without the workload's help.
3. **No end-to-end documentation.** stage0's README covers stage0 with its test payload, stage2's
   covers packing; the full chain exists only in our Makefiles and `tools/cloudtest/`.
4. **`/data` wipe semantics are not communicated.** The key binds every PCR but 10
   (stage2 `PCR-BINDING.md`): a new workload (PCR14), any config change (PCR15), a volume resize
   (PCR5) or a provider firmware update (PCR0-2) re-initializes `/data`. By design (fail closed),
   but a user expecting a persistent disk across upgrades loses data.
5. **Hosting.** Both hops take http(s) URLs, and the UKI can come straight from the stage1
   release. The user's stage2 is fetched on every boot, so its host must stay up and the URLs must
   not expire. The guest has no cloud credentials, so in practice the payload is publicly
   downloadable.
6. **Cloud friction.** EC2: the AMI is in one region (ap-southeast-1); its root volume is 1 GiB;
   the serial console needs account setup. GCP: no image browser, a long mandatory flag list,
   Confidential VMs only (Shielded VMs have no AK certificate, so the chain stops at stage1).
7. **Local testing.** Stage0, stage1 and stage2 are downloaded and assembled by hand; the disk
   must be grown by hand; the harness needs `--privileged`, KVM and iptables (no macOS, most CI
   runners); swtpm has no AK certificate and there is no QEMU platform replay file, so the
   attestation half cannot be rehearsed locally.

## Ideas

- **`lockboot-deploy --release <tag>`.** Fetch and attestation-verify the release's artifacts
  instead of taking local paths: the UKI from the stage1 release to pin, and for local testing
  stage0's `boot.disk` and `efi-vars.ovmf`, so the user does not download stage0 separately.
  Open: one tag for both, or `--stage0` / `--stage1` tags; whether the tool verifies with `gh`
  or embeds the check.
- **A data size flag.** `/data` already grows to fill the disk, so the only size the user picks
  is the disk's. Locally that means growing `boot.disk` (a flag on the tool that prepares the
  local bundle, or on `qemu-test.sh`); in the cloud it is the volume size at launch (EC2
  `BlockDeviceMappings`, GCP `--boot-disk-size`), which a documented launch command covers.
  Growing later changes PCR5 and wipes `/data` (pain point 4).
