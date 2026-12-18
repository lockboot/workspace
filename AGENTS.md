# Lock.Boot workspace conventions

Working conventions for the Lock.Boot repos. This workspace clones the sub-repos as siblings (see
`README.md`); these conventions apply across all of them. Loaded by Claude Code via `CLAUDE.md`
(`@AGENTS.md`) and readable by any agent that reads `AGENTS.md`. Personal, per-user settings live in
`CLAUDE.local.md` (gitignored), not here.

## Memory & preferences

Record durable knowledge in this repo, not in machine-local per-project agent memory (that store is
opaque, unversioned, and does not travel with a checkout):

- **A shared convention or project fact** -> add it here in `AGENTS.md`. It is tracked, so the change
  shows up in the diff and is reviewed when committed -- keep entries terse and factual, and update or
  remove stale ones rather than piling on.
- **A per-user preference or personal fact** (identity, how an individual likes to work) -> put it in
  `CLAUDE.local.md` (gitignored). It may not exist on a fresh checkout -- create it if you need it.
- Prefer both of these over the global auto-memory so the knowledge stays auditable and shared.

## Repos

Measured secure-boot chain: **stage0** (UEFI netboot root of trust) -> **stage1** (netboot UKI, PID-1
loader) -> **stage2** (the payload; the reference stage2 is a payload-agnostic loader -- see its own
`README.md`). Plus **vaportpm** / **vaportpm-zk** (from-scratch TPM 2.0), **common** (shared `no_std`
crates the stages pin by rev, e.g. the HTTP/TLS client), **workspace** (this repo), and **.github**
(org profile, cloned here as `dotgithub`).

Out of scope -- do not fold into the chain or org overviews: **os402** (dormant prior project) and
**wavebend.org** (the commercial arm, under `HarryR/`, not the `lockboot` org).

## Building & testing

- **Only through the Makefile.** The build/run environment is a specific docker orchestration (shared
  `lockboot:build` / `lockboot:harness` images, `/src` mounts, shared `CARGO_HOME`/`RUSTUP_HOME`,
  same-user, KVM/iptables) driven by each repo's Makefile plus the shared `build.mk` (canonical copy
  in stage0, vendored via `make sync-harness`). Never hand-roll `docker run` or bare `cargo`/`docker`
  builds -- the host has no C toolchain outside the image. If a needed check has no Makefile target,
  ask rather than improvise.
- **gnu-host vs musl.** Everything compiles inside `lockboot:build` (gcc + glibc). `rust-lld` cannot
  link glibc *executables* (only self-contained musl/uefi), so gnu-host repos (vaportpm) leave the
  host linker as `cc` and use `rust-lld` + `crt-static` only for musl targets.

## Reproducibility (CI == local, byte-identical)

- `rustflags` live in each repo's **per-target `.cargo/config.toml`**, never a global `ENV RUSTFLAGS`.
  Cargo **concatenates** `rustflags` across config files, so never duplicate a target's flags in both
  the workspace and a sub-repo config (it doubles `-Cmetadata` -> different bytes).
- Byte-parity relies on `--remap-path-prefix` (CARGO_HOME + the rust-src sysroot). **The rust-src
  remap hardcodes the toolchain version and the rustc commit-hash -- update it in stage0 AND stage1
  on every `rust-toolchain.toml` bump**, and keep both repos on the same channel. `SOURCE_DATE_EPOCH=0`.
  Detail in `REPRODUCIBLE-BUILDS.md`; verify a change by sha256-comparing a PR-run artifact against a
  local build.

## CI & branch governance

- Every code repo has a **`ci`** workflow job = `make ci` (fmt-check + `clippy -D warnings` + tests).
  Arch build jobs are named **`build-x86_64` / `build-aarch64`** (clean check contexts, no
  spaces/parens).
- One canonical branch ruleset, **`lockboot-main`**, is applied to every repo by **`tools/rulesets.sh`**
  (`make sync-rulesets` / `make check-rulesets`): PR required (0 approvals), no force-push, no branch
  deletion, **no linear history** (merge commits allowed), admin bypass; required checks =
  `ci build-x86_64 build-aarch64` (stage0/1/2, vaportpm), `ci` (common), `build` (DudeFS), none (.github /
  workspace). The same script sets each repo's merge settings: merge commits on, squash off, rebase
  on, head branch deleted on merge. `sync` also deletes any legacy differently-named ruleset.
  `make check-rulesets` catches drift and is the source of truth for branch protection and merge
  settings -- change the policy in the script, not the GitHub UI.
- Release repos (stage0, stage1, stage2, vaportpm, common; release tags are plain `v*` everywhere) also get,
  from the same script: a **`lockboot-release-tags`** tag ruleset (only admins create release tags;
  none can be moved or deleted) and **immutable releases** (published assets + tag are locked; a bad
  release is deprecated via notes/flags or deleted -- its tag name is never reusable -- not edited).

## Git & PR workflow

- **Commit identity:** use your own GitHub noreply identity (name from `gh api user`, email
  `{id}+{login}@users.noreply.github.com`), set per-repo (`git config`, not `--global`). Never commit
  with the agent/session contact email.
- **Commit messages and PR bodies are plain ASCII** -- no em dashes or smart punctuation; use `-`,
  `--`, `->`, straight quotes. (`git log -1 --format=%B | grep -nP '[^\x00-\x7F]'` should print nothing.)
- **Open PRs as draft** (`gh pr create --draft`); the author marks them ready.
- **One PR per repo per changeset.** Follow-up work for the same changeset is a new commit on the
  open PR's branch, never a sibling PR. A cross-repo changeset is one branch per repo, tested
  together (both arches) before any of it merges -- main only receives sets that work as a whole.
  The open set of PRs is the next stable checkpoint: work found along the way (a fix, a bump, a
  tooling change) joins it rather than starting a new set, and the whole set merges together.
- **Merge with a merge commit** (`gh pr merge <n> --merge --delete-branch`), not squash (squash is
  disabled and merge commits allowed on every governed repo, by `tools/rulesets.sh`).
- **After a merge, `git checkout main && git pull --ff-only` before new work** -- never keep committing
  on a merged branch (its remote is deleted on merge, so new commits diverge and need re-branching).

## Audience & framing

Assume security-literate contributors. Be explicit about threat models, trust boundaries, and
adversarial thinking rather than hand-waving them, and assume fluency in the domains this project
touches -- TPM / measured boot, UEFI, the Linux kernel, `no_std`, syscalls, and cryptography. Skip
introductory framing; be precise.

## Working norms

Implement the literal ask, minimally. No unrequested scope: no invented guards, validation, struct
fields, or "nice to have" constraints. On non-trivial changes, show the diff and wait for approval
rather than applying autonomously; surface a risk (e.g. an unbounded loop) as a question instead of
silently adding a fix. When answering a question, answer only that.

## Ops

Bump stage1's UKI kernel, systemd-boot stub and busybox with `make update-fedora-deps FCOS=<ver>`
(or `KERNEL=<version-release>`) `[SYSTEMD=<version-release>] [BUSYBOX=<version-release>]`
(regenerates the generated `tools/build-uki/fedora-deps.mk` and the vendored signature headers in
`tools/build-uki/sigs/` -- do not hand-edit). The values have no package name: `KERNEL=7.3.9-200.fc44`
(`kernel-7.3.9-200.fc44` 404s). `SYSTEMD` and `BUSYBOX` default to Bodhi's latest stable, so a
kernel-only bump passes both at their current `fedora-deps.mk` values. koji keeps every build's **unsigned** RPMs but prunes the signed copies of superseded
builds, so builds fetch the unsigned RPM and rebuild the signed one with the vendored header, then
check the SHA256 pin and GPG-verify against the per-release key in `tools/build-uki/keys/` (the trust
anchor -- commit and fingerprint-verify a new `fNN` key before bumping the Fedora major).

## Cloud test runs

- One VM at a time; ask before each launch, naming the config, the cap and the question it
  answers. Never batch launches. A launch the auto-mode classifier blocks is not retried another
  way: hand the user the command to run.
- Spot, `--max-run-duration=3m` (a stage0 probe boot takes ~2.5 min including the payload's
  60 s hold; a full chain about 30 s; 3 min still shows ~8 boots of a reset loop). 5m at most.
- Create and follow in ONE `make deploy-exec` command (`gcloud compute instances create ... &&
  get-console.sh <vm> <zone> --follow`): GCP serves no serial output once the instance stops,
  and a guest power-off leaves it TERMINATED within seconds.
- Keep the test payload's 60 s flush hold in the cloud (no `--nosleep`); it is what gives the
  follower time to attach.
- Anything that powers off quickly (the full chain: `pcr-dump` exits at once) also needs
  instance metadata `serial-port-logging-enable=true`, read back after the stop with
  `gcloud logging read 'resource.type=gce_instance AND logName=projects/<p>/logs/serialconsole.googleapis.com%2Fserial_port_1_output AND labels."compute.googleapis.com/resource_name"=<vm>' --order=asc --format='value(textPayload)'`.
  Entries split long lines: concatenate them, then split on the literal `\r\n`. gcloud takes a
  single `--metadata`, so add the key to the existing list. Filter by
  `resource.labels.instance_id` (read the id before deleting), not the name: a reused VM name
  pulls in earlier runs' logs.
- Every GCE instance is created with metadata `serial-port-enable=true`: without it there is no
  serial port and so no console output to read. Settled; not an open question.
- GCP full-chain runs (stage1 onward) need a Confidential VM (SEV / SEV-SNP): stage1 attests
  before running stage2, and GCE provisions AK certificates only on Confidential VMs. Plain
  Shielded VMs are for stage0 probes only.
- EC2 (x86_64; Graviton firmware has no network stack for stage0): spot, through
  `tools/cloudtest/ec2-run.sh`. EC2 has no `--max-run-duration`, so the cap is client-side: the
  instance terminates itself when the guest powers off, and `ec2-serial.sh` terminates one still
  running at the cap. The console comes over the EC2 Serial Console (account access enabled by
  root; `get-console-output` loses most of a full chain). Any Nitro instance runs the full chain:
  the NitroTPM AK is bound by the Nitro attestation document. Root-only AWS actions go in
  `make deploy-shell-aws-root`, which `deploy-exec` never reaches.
- Delete the instance as soon as the follower reports it stopped, as its own announced step.
  Record every created resource in the run's `cloudtest/<run>/teardown.txt`.
