---
name: ocs-version-bump
description: Bump the default Open Cluster Scheduler (OCS) version in the quickinstall repo (ocs.sh and its container copies) to a new release published on open.clusterscheduler.io, verify the packages and generated URLs, and smoke-test the install in a container. Use this whenever the user mentions a new OCS release, "update/bump OCS", "new version is out", "add 9.1.x / 9.2.x to quickinstall", or asks whether quickinstall, its Docker images or docker compose clusters are on the latest OCS, even if they do not say "bump".
---

# OCS version bump in quickinstall

The default OCS version lives in one place, `OCS_VERSION="${OCS_VERSION:-X.Y.Z}"`
in `ocs.sh`, which exists as three byte-identical copies (root,
`containers/openSUSE/15.6/`, `containers/Rocky/9/`). The Dockerfiles and the
`docker-compose.yml` files pin no version: they copy their directory's `ocs.sh`
at build time and compose passes `OCS_VERSION` through from the shell. So a
bump is five lines in each of the three `ocs.sh` copies, followed by proof
that it works.

This recipe covers releases from 9.1.6 on, which have stable URLs on
open.clusterscheduler.io (overview:
`https://open.clusterscheduler.io/automation`). Releases up to 9.1.5 use the hpc-gridware.com
download IDs described in `references/legacy-download-ids.md`.

All scripts live in this skill's `scripts/` directory and are run from the
repository root.

## 1. Find the target version

If the user names a version, use it. Otherwise ask the discovery API:

```sh
curl -s https://open.clusterscheduler.io/api/versions
```

Take the entry with `"is_latest":true` and `"is_stable":true`. Skip nightlies
and pre-releases (betas). Only the list endpoint exists:
`/api/versions/<v>` returns 404. Read the current default with
`grep -n 'OCS_VERSION:-' ocs.sh containers/*/*/ocs.sh`.

If the new release opens a new series (9.2.0, 10.0.0), look at the version
gating in `main()` (the `9.0.*|9.1.[0-6]` globs that make MUNGE and TLS
default to on) and the feature notes in AGENTS.md. Any new version falls into
the `*` branch, so MUNGE and TLS default to on. Tell the user if the release
notes mention a new installer switch that might need its own threshold.

## 2. Verify the packages exist before editing

```sh
sh .agents/skills/ocs-version-bump/scripts/check-packages.sh X.Y.Z
```

This checks that all five packages (`bin-lx-amd64`, `bin-lx-arm64`,
`bin-ulx-amd64`, `common`, `doc`) answer with gzip data. Stop if any is
missing, because the installer would fail for users on that architecture.

### Release of an older branch (for example 9.0.14)

The default stays. `bump-version.sh` does not apply; edit the three
identical `ocs.sh` copies by hand, four lines each: add the version to the
stable-URL case `"9.1.6"|...` in `get_download_urls()` (open.clusterscheduler.io
also hosts 9.0.x), to the validation case in `main()` and to both
"Supported versions" messages, keeping the list sorted. Then continue with
steps 2, 4 and 5 for that version. The `9.0.*` globs already turn MUNGE and
TLS off, so run the smoke test with `EXPECT_SECURITY=none`.

## 3. Bump

```sh
sh .agents/skills/ocs-version-bump/scripts/bump-version.sh OLD NEW
```

The script refuses to run unless the three copies are identical and the
current default is OLD. It then changes exactly five lines per file:
- the default `OCS_VERSION`
- the stable-URL case in `get_download_urls()`
- the validation list in `main()`
- both "Supported versions" messages

It runs `sh -n` and `bash -n` on each file and checks that the copies are
still identical afterwards.

Do not change the other mentions of older versions. Phrases like "since
9.1.7", "9.1.7 or later" and the `9.1.[0-6]` globs in ocs.sh, README.md,
AGENTS.md, the Dockerfiles, compose files and container READMEs mark when a
feature started (TLS, the MUNGE/TLS defaults). They do not name the current
version, and "fixing" them would break the version gating.

## 4. Verify the generated URLs

```sh
sh .agents/skills/ocs-version-bump/scripts/verify-urls.sh X.Y.Z
```

This sources ocs.sh without its `main` call and compares the URLs it builds
with the expected stable ones. It also checks that an unknown version is
rejected with the updated list. A line "Starting Open Cluster Scheduler
installation..." printed while sourcing is harmless.

Also run the cross-distro parity check from AGENTS.md (no output means in
sync).

## 5. Smoke test (required, not optional)

A green diff does not prove that the release installs. The user expects a
real install every time.

### Single node (default)

Run it in the background, because it takes about 3-5 minutes:

```sh
bash .agents/skills/ocs-version-bump/scripts/smoke-test.sh X.Y.Z [containers/Rocky/9]
```

The script builds the image under its own tag `qi-smoke:X.Y.Z` and runs it as
container `qi-smoke-XYZ`. It waits for "installation completed successfully"
(and fails on errors or a stopped container), then checks:
- `qstat -help` reports the new version
- `security_mode` is `munge,tls` and munged is running
- `qhost`, and `qstat -f` showing `all.q` and `slurm.q`
- a `qsub -sync y` job and `qacct -j`
- `sbatch` plus `sacct -j`

Finally it removes its own container and image. `KEEP=1` leaves them for
inspection. Set `EXPECT_SECURITY` when the user disabled MUNGE or TLS.
openSUSE is the default; run Rocky too if the user wants both distros
covered.

Two known quirks the script already handles, so don't report them as
regressions:
- `qacct` is empty right after a job. Records are flushed after a delay, so
  the script waits about 20 seconds.
- Plain `sacct` and `sacct -a` print an empty table (slurm-shim behaviour),
  so the script uses `sacct -j <id>`.

### Multi-node compose (when the user asks for it)

Check what is running first:

```sh
docker ps -a --format '{{.Names}}\t{{.Status}}\t{{.Label "com.docker.compose.project.working_dir"}}'
for n in $(docker network ls --format '{{.Name}}'); do
  echo "$n $(docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' "$n")"; done | grep 10.100
```

The container names `ocs-master`, `ocs-worker1` and `ocs-worker2` and the
10.100.0.0/16 subnet are hardcoded in quickinstall, but the user's other
projects reuse them (for example a qontrol-demo compose project). A cluster
with those names is therefore not necessarily a quickinstall cluster.
`docker compose down -v` deletes that cluster's installation and job history
for good. Only run it on a project whose working_dir is
`quickinstall/containers/<distro>`. If the names or the subnet belong to
another project, ask the user. Offer these options:
- stop that project with `docker compose stop` (keeps its volumes)
- fall back to the single-node test
- remove it, only with their explicit OK

When it is clear:

```sh
cd containers/<distro> && ./preflight.sh
docker compose down -v          # this quickinstall project only
docker compose up -d --build
```

Then run the same checks from `ocs-master` and confirm that `qhost` lists
three hosts. A rebuild is always needed after a bump: an image built earlier
still contains the old ocs.sh. An existing compose cluster also keeps its old
installation in the `ocs-install` volume until `down -v`, because
`startup-master.sh` skips the install when `settings.sh` exists.

## 6. Leftovers to raise, not silently change

- `LABEL version="..."` in `containers/openSUSE/15.6/Dockerfile` and
  `Dockerfile.multinode` is image metadata that has fallen behind (the Rocky
  Dockerfiles have none). Ask the user whether to remove it or update it.
- `containers/openSUSE/15.6/drmaa-latency/` defaults to a fixed benchmark set
  (9.1.2 9.1.3 9.1.4). It is not part of a bump.
- `README.md` says "installs the latest release (like 9.0.9)". The example is
  stale; mention it.

## 7. Report and hand over

Summarize:
- the version change and the lines changed (`git diff --stat` shows
  `5 +++++-----` per ocs.sh copy)
- the package and URL checks
- the smoke test results as PASS/FAIL lines
- what was not tested (other distro, compose)

Leave committing to the user unless asked. Suggest a commit message in
the repo's style, for example `Bump OCS version to X.Y.Z`.
