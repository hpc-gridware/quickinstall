# quickinstall

Installer and Docker setups for Open Cluster Scheduler (OCS, formerly known
as Sun Grid Engine) and Gridware Cluster Scheduler (GCS). `ocs.sh` installs
OCS on a host or in a container. `containers/Rocky/9` and
`containers/openSUSE/15.6` build a single-node image and a 3-node
docker compose cluster (`ocs-master`, `ocs-worker1`, `ocs-worker2`).

## Skills

Agent skills in Agent Skills format. Read the matching SKILL.md before
doing the task.

- `skills/ocs-sandbox-cluster` - create, check, use, reset and remove a
  disposable OCS/GCS cluster (`scripts/cluster.sh`).
- `skills/ocs-cluster-admin` - change OCS configuration (queues, PEs,
  complexes, resource quotas, ...) non-interactively; submit and read jobs;
  Slurm/PBS/LSF to OCS mapping.
- `skills/ocs-config-change` - rehearse a configuration change in a sandbox:
  snapshot, change, test, diff, rollback, change report.
- `skills/ocs-upgrade-rehearsal` - compare a configuration and workload
  across OCS versions before an upgrade or migration.
- `skills/ocs-workload-recipes` - test workloads for EDA, bioinformatics
  (Nextflow, Snakemake), MPI and agents running inside the cluster.
- `skills/ocs-container-mpi` - multi-node MPI and GPU jobs from Apptainer images:
  container queue, job scripts, image recipes, troubleshooting.
- `.agents/skills/ocs-version-bump` - maintainers: add a new OCS release to
  `ocs.sh`.

`skills/` and `agents/` form the Claude Code plugin
`open-cluster-scheduler-sandbox` (`.claude-plugin/`). Develop it with
`claude --plugin-dir .`. `.claude/skills` is a symlink to `.agents/skills`.

## Driving a cluster (agents)

- Run commands non-interactively: `docker exec <c> bash -lc '<cmd>'`.
  Never `-it`. The login shell loads the OCS environment
  (`/etc/profile.d/ocs.sh`).
- Put a time limit on every OCS client call (`timeout 60 qstat ...`). With
  munged down, clients retry forever instead of failing.
- Ready means: every node has an `all.q@<host>` instance in `qstat -f` and a
  probe job finishes. `qhost` alone only proves execd contact.
- Change configuration with files (`qconf -s* > f`, edit, `qconf -M*`/`-A*`)
  or `qconf -mattr/-aattr/-rattr`. The editor forms (`qconf -mq` etc.)
  wait for an editor and hang.
- Only one compose cluster per host: container names and the
  10.100.0.0/16 subnet are fixed (hardcoded in the startup scripts and the
  compose files), and other projects (qontrol demo,
  slurm-shim tests) reuse them. Before `docker compose down -v`,
  `docker rm` or `docker volume rm` check that the container's label
  `com.docker.compose.project.working_dir` is your own directory. If not,
  stop and ask.
- `docker compose down` keeps the installation; `down -v` deletes it, job
  history and the MUNGE key. `OCS_VERSION`, `OCS_MUNGE`, `OCS_TLS` and
  `OCS_SLURM_SHIM` only act on the first start, so changing them needs
  `down -v`.
- Flags accept only the literal `true` (`OCS_MUNGE=1` means false).
- Jobs stuck in `qw` after the host slept: restart the scheduler thread
  with `qconf -kt scheduler; qconf -at scheduler`.

## Repository rules (maintainers)

### ocs.sh exists three times

`ocs.sh`, `containers/openSUSE/15.6/ocs.sh` and `containers/Rocky/9/ocs.sh`
are identical and always change together. New OCS releases: use the
`ocs-version-bump` skill. Since 9.1.6 packages have stable URLs on
`https://open.clusterscheduler.io/download/ocs-X.Y.Z/` (overview
`https://open.clusterscheduler.io/automation`, discovery API
`/api/versions`, rate limit 30 downloads and 60 API calls per minute).
Older versions keep hardcoded hpc-gridware.com links;
`OCS_DOWNLOAD_SOURCE=clusterscheduler` fetches any version from
open.clusterscheduler.io instead.

### Cross-distro parity

The two distro directories provide the same clusters. Distro knowledge
lives only in their Dockerfiles and READMEs; everything else is an identical
copy that must be changed in both places. Do not abstract this: two distros
do not justify a shared core, and Docker build contexts cannot reach outside
their directory. Byte-identical files: `docker-compose.yml`,
`startup-master.sh`, `startup-worker.sh`, `preflight.sh`, `ocs-env.sh`,
`ocs-banner.sh`, `ocs.sh`, `start-munged.sh`, `.gitignore`. Check (no
output means in sync):

```bash
for f in docker-compose.yml startup-master.sh startup-worker.sh \
         preflight.sh ocs-env.sh ocs-banner.sh ocs.sh start-munged.sh .gitignore; do
    diff containers/openSUSE/15.6/$f containers/Rocky/9/$f
done
```

Helper scripts for agents belong in a skill's `scripts/`, not in the distro
directories. `slurm-shim/test/cluster` and `qontrol/dev/demo-env` use the
distro directories unchanged; keep names, subnet and behavior stable.

### MUNGE, TLS and slurm-shim

`OCS_MUNGE` and `OCS_TLS` default to `true` from 9.1.7 on and to `false`
before (resolved in `main()`). The images force `OCS_MUNGE` and
`OCS_SLURM_SHIM` on (compose: `OCS_MUNGE=${OCS_MUNGE:-true}`, single node:
`ENV`); `OCS_TLS` follows the version default.

- `OCS_MUNGE=true`: `setup_munge()` installs munge, creates
  `/etc/munge/munge.key` if missing (never overwrites one), starts munged,
  then `inst_sge -munge`. Ignored with a warning for 9.0.x.
- `OCS_TLS=true`: `setup_openssl()` installs OpenSSL 3 if `libssl.so.3` is
  missing (OCS dlopens it), then `inst_sge -tls` (with MUNGE:
  `security_mode munge,tls`). Ignored before 9.1.7 and on ulx-amd64. OCS
  creates the certificates; the images ship OpenSSL 3 for the workers
  (`openssl-libs` / `libopenssl3`).
- `OCS_SLURM_SHIM=true`: `install_slurm_shim()` runs the latest slurm-shim
  release `install.sh` (checksum-verified, `$SGE_ROOT/slurm-shim`, PE
  `slurm-shim`, queue `slurm.q`) and sets `execd_params
  ENABLE_ADDGRP_KILL=TRUE`. Failure is a warning. `SLURM_SHIM_VERSION` pins
  a release.

inst_sge pre-check patch: in `-auto` mode `inst_sge -munge` runs
`systemctl status munge.service` when a `systemctl` binary exists (the
munge packages pull in systemd) and aborts when it fails; systemd is not
PID 1 in containers. `install_ocs()` seds the `type
systemctl` line in `util/install_modules/inst_common.sh` into the PID 1
test from `util/arch_variables` (like the `util/arch` and `filestat`
patches). A PATH wrapper does not work, `inst_sge` hardcodes `PATH`. Drop
the patch once upstream fixes the check in all supported 9.1.x.

In the containers the master creates the key in the `munge-key` volume
(`/etc/munge`, read-only on workers); no image may contain a key (the
openSUSE package generates one, the Dockerfiles delete it). Workers and
restarting masters run `start-munged` when the shared `bootstrap` file says
`security_mode munge`, so the installation decides, not an environment
variable. The single-node `/startup.sh` (generated in the
Dockerfiles) does the same on restart.
slurm-shim's own test cluster builds on `containers/openSUSE/15.6` and must
start with `OCS_SLURM_SHIM=false`.

### Conventions

POSIX sh or bash, ASCII only in code and comments, `sh -n` and
`shellcheck` clean. Keep it simple: no shared abstractions for two cases.
