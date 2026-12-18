---
name: ocs-sandbox-cluster
description: Create, check, use, reset and remove a disposable Open Cluster Scheduler (OCS, formerly known as Sun Grid Engine / SGE) or Gridware Cluster Scheduler (GCS) test cluster in Docker - single node or 3 nodes, any supported version, with MUNGE, TLS and the Slurm commands (slurm-shim). Use this whenever the user wants a sandbox, throwaway or test Grid Engine cluster, wants to try qsub/qconf/sbatch somewhere safe, asks whether the test cluster is healthy or ready, sees jobs stuck in qw in it, or wants it reset or torn down. Not for administering a real production cluster.
license: Apache-2.0
---

# OCS sandbox cluster

`scripts/cluster.sh` in this skill builds clusters from the quickinstall
container setups (`containers/Rocky/9`, `containers/openSUSE/15.6`). It
finds them three directories above the script; elsewhere set
`QUICKINSTALL_DIR` to a quickinstall checkout. It copies the chosen distro
directory into a work dir (default `./.ocs-sandbox`), so the checkout stays
untouched, and it prints `PASS`, `FAIL` and `INFO` lines plus a final
`key=value` line. Exit 0 means success, 1 a failed check (read the `FAIL`
line, do not retry blindly), 2 a usage error; `exec` returns the exit code
of the command, 124 when its time limit was hit.

## Rules that always apply

- Run cluster commands through `cluster.sh exec -- '<cmd>'` or
  `docker exec <node> timeout 60 bash -lc '<cmd>'`. Never `docker exec -it`,
  never interactive tools. The login shell (`bash -lc`) loads the OCS
  environment.
- Every OCS client call needs a time limit: with munged or the qmaster down,
  `qstat`, `qsub` and `qconf` retry forever instead of failing.
  `cluster.sh exec` adds one (default 300 s, `--timeout S`).
- Change configuration only with files or `qconf -mattr/-aattr/-rattr`.
  `qconf -mq`, `-mconf`, `-msconf` and the other editor forms wait for an
  editor and hang. See the `ocs-cluster-admin` skill.
- `up` and `wait` take up to 20 minutes, `smoke` a few minutes: longer than
  a default shell tool timeout. Run them in the background or with the
  longest timeout the tool allows. If `up` was cut off, run `cluster.sh wait`
  (it continues with the same sandbox), or `cluster.sh up` without options
  if no container runs yet; never answer a cut-off `up` with `down --wipe`.
- Act only on the sandbox you created. `cluster.sh` refuses to touch
  containers whose owner label points elsewhere; never work around that with
  `docker rm`, `docker compose down -v` or `docker volume rm`. Ask the user.
- Never print or copy `/etc/munge/munge.key` or the TLS keys.

## 1. Choose the cluster shape

| Need | Shape |
|---|---|
| Try commands, config, a version, a quick job test | `--nodes 1` (default): one container, runs as root, about 3 min |
| Several exec hosts, host groups, PEs across nodes, MPI, sshd, user `gridware` | `--nodes 3`: `ocs-master`, `ocs-worker1`, `ocs-worker2` on 10.100.0.10-12, about 5 min |

- `--version X.Y.Z` (9.0.5 to 9.0.15 and 9.1.0 to 9.1.8, default the
  latest 9.1; `sh ocs.sh` with an unknown version prints the list). `--distro rocky` (default) or
  `opensuse`.
- MUNGE and slurm-shim are on, TLS is on from 9.1.7. Opt out with
  environment variables on the first start, for example
  `OCS_TLS=false OCS_SLURM_SHIM=false cluster.sh up`. Flags accept only the
  literal `true`/`false`.
- GCS (Gridware Cluster Scheduler): GCS packages are not public. If the user
  has them, `--package-dir DIR` with `gcs-X.Y.Z-bin-<arch>.tar.gz`,
  `gcs-X.Y.Z-common.tar.gz` and `gcs-X.Y.Z-doc.tar.gz`; also works for
  pre-downloaded OCS packages (no download, faster repeat runs).
- Only one 3-node cluster can run per host: container names and the
  10.100.0.0/16 subnet are fixed. If `up` reports a foreign `ocs-master` or a
  network in 10.100.0.0/16, tell the user which project owns it and stop.

## 2. Start and wait

```sh
scripts/cluster.sh up --nodes 3 --version 9.1.8
```

`up` builds, starts and then runs `wait`: ready means one `all.q@<host>`
instance per node and a probe job that finishes. `qhost` listing a host only
proves that its execd reached the qmaster. Use `--workdir DIR` before the
command (`cluster.sh --workdir DIR up`) to keep several sandboxes apart;
all later commands need the same `--workdir`. Single-node sandboxes can
run side by side with different `--name` values.

`up` without options starts the sandbox of the work dir again with the
options it was created with (installation and job history kept). Options
that differ from the existing sandbox are refused. Version and security
settings only act on the first start; to change them, `down --wipe` and
`up` again, which deletes the installation and job history: confirm with
the user first.

## 3. Use it

```sh
scripts/cluster.sh status                        # key=value health line
scripts/cluster.sh exec -- 'qstat -f'
scripts/cluster.sh exec --node ocs-worker1 -- 'qhost -F'
scripts/cluster.sh exec --user gridware -- 'qsub -b y -o /dev/null -j y sleep 60'
scripts/cluster.sh smoke                         # job per node, array job, sbatch, qacct
scripts/cluster.sh exec -- 'man -P cat sge_pe 2>/dev/null | col -b'  # man pages of this version
```

- The sandbox has the man pages of its OCS version; read them as shown in
  `ocs-cluster-admin` ("Man pages") instead of relying on memory.

- 3-node: `/home/gridware` is shared by all nodes and is the work dir's
  `cluster/data` on the host, so job scripts and outputs can be written and
  read from the host. Submit as `gridware` (has sudo) for realistic tests;
  root is a manager.
- Single node: only root, no shared host directory; copy files with
  `docker cp`.
- Wait for jobs with `qsub -sync y` (works in all versions; 9.1 prefers
  `-sync x`) or `qsub -terse` plus `qstat -j <id>`; poll with a limit (for
  example 30 times 10 s), never in an endless loop. The `qacct -j <id>`
  record appears within about 20 s after the job ends; retry for up to 60 s.

## 4. Reset

Pick the smallest level that does the job:

1. Jobs: `cluster.sh exec -- "qdel -u '*'"`.
2. Configuration: restore a snapshot with the `ocs-config-change` skill.
3. Job files (3-node): delete files in the work dir's `cluster/data`, keep
   `.bashrc`.
4. Everything: `cluster.sh down --wipe`, then `up`.

## 5. Stop or remove

```sh
scripts/cluster.sh down          # stop, keep installation and job history
scripts/cluster.sh down --wipe   # remove containers, volumes, images, work dir
```

Remove the sandbox when the task is done unless the user wants to keep it,
and say which one you kept.

## When something is wrong

Read `references/troubleshooting.md` for symptom, check, fix and where the
logs are. The most common case: jobs stay in `qw` although hosts are free,
typically after the host slept; the fix is to restart the scheduler thread
(`qconf -kt scheduler; qconf -at scheduler`).
