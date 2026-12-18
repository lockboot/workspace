# WIP release TODO

Outstanding items for the current release. Resolved items are removed, not ticked; git history
has them. Every cloud-platform claim cites the doc or the observed behaviour it rests on.

## This release: GCP x86_64

Scope: GCP Confidential VMs: n2d SEV / SEV-SNP and c3 TDX. EC2 x86_64 is being brought up
(below); Arm on either cloud is out of scope (Deferred) and does not hold the release.

The changeset is merged (2026-11-18): lockboot/stage0#14, lockboot/stage1#22, lockboot/stage2#5
and lockboot/workspace#6, on vaportpm v0.4.1.

In order:

- [x] **stage1 kernel bump** to Fedora CoreOS stable 44.20261023.3.1: kernel 7.2.11-200.fc44
      (from 7.0.12-201), systemd-boot stub 259.10-1.fc44 (from 259.6-1). Kernel 7.2 has no
      `hkdf` module (nvme-auth no longer needs it), so `init` and `build.sh` drop it. `build.sh`
      extracts exactly the RPMs `fedora-deps.mk` pins, and `update-fedora-deps` removes the
      previous ones: before, a bump without a clean silently rebuilt the old kernel.
- [x] **Local `make selftest`, both arches** (2026-11-18): ALL PASS on the final trees (stage0
      without the debug record, commit-date `os-release` in stage0 and stage1, Fedora tag from
      the pinned kernel). UKI sha256: x86_64 `fecbe639b4bb9fa0`, aarch64 `fef50d8d91a5510f`;
      unsigned `stage0.efi`: x86_64 `888872691851329e`, aarch64 `d025bcc8739882e3`. CI's builds
      of the same heads are byte-identical on both arches (stage0 through PCR4 and the unsigned
      body; every file in stage1's artifact).
- [x] **GCP gate on the final heads** (2026-11-18, cloudtest `be236c1f6330`,
      `tools/cloudtest/`): n2d SEV, n2d SEV-SNP and c3 TDX each GATE PASS. Per VM, on both payload
      boots: stage1's attestation verifies (vaportpm-verify v0.4.1), its nonce is sha256(stage2),
      the quoted PCRs replay against the golden platform file with the attested GPT digest, the
      final PCRs replay with stage2's file (unsigned; covers PCR14 / PCR15), and `/data` survives
      the reboot after the provisioning reboot. stage0 `stage0-45bb278f8fed` (stage0#14 head),
      UKI `e0bc2bbc860aa046` (= CI's build of stage1#22's head), stage2#5 head plus the
      pivot-init evidence printout. Shielded (non-confidential) VMs are not tested: no AK
      certificate, so the chain stops at stage1. The run predates two byte changes: stage0 without
      the linker's debug record, and the UKI's `os-release` version string. Not re-run (decided
      2026-11-18): the mechanisms are unchanged and the replay is reproducible end to end.
- [ ] **Tag stage0, stage1, stage2 `v0.3.0`** (`RELEASING.md`), a synchronised pre-release; after
      it each stage releases on its own cadence (decided 2026-12-16). The bump is in the 0.3.0
      checkpoint below. These are the first tags under the release workflows, so confirm: the draft-then-publish
      release (proven only on vaportpm), the attestation subject names (`gh attestation verify
      --format json`), the release-notes edits made by later jobs, the first ghcr package push
      (org package-creation policy unknown), stage1's multi-arch `release-docker` build with
      `docker/setup-qemu-action`, and `stage0/tools/publish/{ec2,gcp}/create.sh <arch> <tag>`
      against the new stage0 release (its `--source-ref refs/tags/<tag>` and `gh release
      verify-asset` checks are tested only against vaportpm v0.4.1).

## Open

Which of these block the release is undecided.

- [ ] `CONSOLE-OUTPUT.md` matrix is out of date: local aarch64 UEFI ConOut is captured now
      (`stage0/build/aarch64/boot-*.log` carry the `stage0:` lines), and GCP x86_64 captured all
      three paths (2026-11-09/10). EC2 x86_64: stage0's ConOut is captured (probe, 2026-12-15);
      kernel and userspace wait on the full-chain run (below).
- [ ] `REPRODUCIBLE-BUILDS.md` says nothing about the varstores.
- [ ] No Makefile target for the verbose gvnic build: `STAGE0_FEATURES=verbose` enables stage0's
      own feature, which does not forward to the `gvnic` crate's.

## EC2 (account restored 2026-12-15)

- [ ] **0.3.0 checkpoint** (merge together after review): lockboot/stage0#17, lockboot/stage1#26,
      lockboot/stage2#6, lockboot/common#1 and the workspace's `platform-files` PR. stage0, stage1 and stage2 at
      0.3.0 (every crate; `make update-lock` re-locks the workspace's own entries).
      stage0 releases the platform files (`platforms/*/*.replay.json`, moved from the
      workspace); stage1 releases `lockboot-deploy-{x86_64,aarch64}-linux-musl`. Also in it:
      stage2's erofs-builder packs tar input with `mkfs.erofs --tar` (`make test-erofs-builder`,
      in CI); stage1 on kernel 7.3.9-200.fc44; stage0's `ena` quiesces the device at
      ExitBootServices (lockboot/stage0#18); `qemu-test.sh --disk-size`, `launch.sh
      --root-size`. HTTPS (lockboot/stage0#16): stage0 and stage1 share `lockboot-http` from
      the new lockboot/common (HTTP/1.1, TLS 1.3 only, redirects), stage1 drops reqwest, both
      hops admit `https://`, stage1 releases `linux-<arch>.efi` standalone. Local: stage0
      fetched a GitHub release asset over HTTPS (redirect, real CAs, pin); the full chain booted
      from S3 HTTPS URLs with an IP-literal first mirror rejected by both stages
      (`NotValidForName`) (2026-12-18, cloudtest `ebd408b8c8f0`). Gate (decided 2026-12-16, interim pre-release): CI green plus CI parity,
      then the release checks after tagging. EC2 gate on these trees, HTTPS on both hops: GATE PASS
      (2026-12-18, cloudtest `c3041f8038c0`, c6i.large, `--root-size 4`, `CLOUDTEST_SCHEME=https`):
      stage0 fetched the UKI (CI's `9b6fe68f`) and stage1 fetched stage2 from S3 over TLS 1.3;
      attestation, nonce, quoted and final PCR replay on both payload boots, `/data`
      persistence; stage0 logs the ENA teardown armed and Linux's `ena` probes normally after it.
      GCP not re-run (last 2026-11-18 `be236c1f6330`); since then both stages' fetch code changed
      (lockboot-http) on every platform, so a GCP run would be the first over gvnic with it.
- [ ] **EC2 scope: x86_64 Nitro v4+ without local NVMe** (decided 2026-12-18; NitroTPM
      attestation starts at v4). Probes 2026-12-18: `ena.efi` failed on Nitro v5/v6, which need
      LLQ TX (iPXE c1badf7), the LLQ `mode` echoed, `driver_version` kept at the magic 2 (iPXE
      f88761e), ring depth == fill (iPXE b2e8468, v6 drops packets otherwise), and BAR2 written
      directly (above 4 GiB on i7ie / c8i, where firmware PciIo rejects the write); all in
      lockboot/stage0#17. With them: c6i.large (v4), i7ie.large (v5), c8i.large (v6) all reach
      DHCP, the HTTPS fetch and the payload. c8i measures PCR0-2 exactly as c6i, so one platform
      file covers both: `platforms/ec2/ec2-x86_64-nitro456.replay.json` (was
      `ec2-c6i-large`). Instance-store types are out: the firmware adds a boot option per local
      NVMe disk with its serial, which the attestation does not carry (lockboot/vaportpm#16;
      i7ie, and per AWS both x86_64 Nitro v5 families). AMD (c6a, c7a) unprobed; c8a is not
      offered in ap-southeast-1. EC2's serial console attaches 7-11 s after launch: stage0
      output from before that is never captured (the `console-probe` build holds 30 s).
- [ ] ENA logging / `[S.mmm]` timestamps.
- [ ] `ec2/launch.sh` has no argument passthrough. (Root-volume size: `--root-size`, in the
      0.3.0 checkpoint; on EC2 2026-12-18, `--root-size 4` gave `/data` 3896 MiB.)

## Deferred

- [ ] **Arm: GCP t2a and EC2 Graviton.** Neither firmware has a network stack above SNP (no MNP /
      IP4 / DHCP4 / TCP4); stage0 would have to embed one. On Graviton (c7g.medium, 2026-12-15)
      stage0's ENA driver also reads all-ones from the device registers and fails its reset. No
      Arm PCRs until then. Reported for Graviton2/3 (user's notes, 2026-12-18): the UART is PCI
      `1d0f:8250` at `00:01.0`, registers at BAR0; the ACPI SPCR base can point at the ENA's
      BAR0 (its PCI fields are right); firmware leaves the UART's PCI memory-enable bit off. Also unrun: whether any GCP Arm series accepts
      `--confidential-compute-type=CCA`.
- [ ] **`init_on_free=1` kills the TD on GCE TDX** (silent reset; dropped, `init_on_alloc=1`
      kept). Root cause unknown. A triple fault and a TD kill look the same from inside; a #DF
      handler that dumps state first would tell them apart.
- [ ] gVNIC DQO: offered on c3 next to GQI_QPL and not needed. Revisit only if a series stops
      offering GQI_QPL.
- [ ] vaportpm-zk's `Cargo.lock` pins vaportpm 0.1.0 (785438f) though its manifest follows
      `branch = "main"`; re-lock and re-run its tests when it is next touched.
- [ ] After the release: a TDX quote / SNP report as supplementary attestation (like Nitro's NSM
      document), binding the vTPM attestation to hardware evidence.

## Notes not recorded elsewhere

- Do not run any `make -C stage0` target that depends on the keys (`build-*`, `boot-*`,
  `smoke-boot-*`, `selftest-*`) while a cloud image built from the current keys is in use: it
  re-mints PK / KEK / db, re-signs `BOOT*.EFI` and rewrites the varstores.
  `HAZMAT_WARNING_NO_REGEN_KEYS_DEV_ONLY=1` reuses `build/keys` for dev loops only.
- GCP project `lockboot`: the org policy `iam.allowedPolicyMemberDomains` is overridden on this
  project only, so `gs://lockboot-test` can be a public-read payload mirror. Buckets `lockboot`
  and `lockboot-test` are kept empty between runs.
- AWS: S3 bucket `lockboot-ap-southeast-1` serves the netboot bundle over plain http; objects
  are made readable by a `public-read` ACL at upload (`ec2-setup.sh`). Kept empty between runs.
- Stopping the host `docker exec` does not stop the in-container process: run console followers
  under an in-container `timeout`.
- Decided 2026-11-18, pre-release software: images are published to one region, and there is no
  image deprecation step. stage1's `v0.1.0` / `v0.2.0` are pre-releases and stay as they are.
- Decided 2026-12-16: stage0 releases carry the platform files (stage0 releases least often;
  stage1 follows the kernel, stage2 is userland), and its cloud images are public, their IDs in
  the release notes, so anyone can boot the public image with their own pinned stage1 / stage2
  and verify from release assets alone.
- `lockboot-deploy create --args` applies to `_stage2` only. `_stage1.args` would become the UKI's
  LoadOptions, which it ignores under Secure Boot, so this is left as is.
