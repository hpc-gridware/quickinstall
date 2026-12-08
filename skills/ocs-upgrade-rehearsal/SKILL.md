---
name: ocs-upgrade-rehearsal
description: Rehearse an Open Cluster Scheduler (OCS, formerly known as Sun Grid Engine / SGE) or Gridware Cluster Scheduler version upgrade, or a migration from Sun/Son of/Univa Grid Engine, in disposable sandbox clusters - run the old and the new version side by side, carry the configuration over, run the same workload on both and report configuration and behavior differences and changed defaults. Use this whenever the user plans an upgrade (for example 9.0.x to 9.1.x), asks whether their configuration or job scripts will work on a newer version, wants to compare versions, or plans and validates a move from another Grid Engine or from Slurm to OCS (translating single job scripts is ocs-cluster-admin).
license: Apache-2.0
---

# Upgrade and migration rehearsal

Rules that always apply:

- Only sandboxes are changed. Production is touched at most by a human
  running the read-only `export-config.sh` there; the production upgrade
  itself is not part of this skill.
- `restore-config.sh` deletes objects that are not in the snapshot and
  refuses containers not created by `cluster.sh`. Never point it, or any
  `qconf` change, at another cluster.
- `cluster.sh up` takes up to 20 minutes per sandbox: run it in the
  background or with the longest tool timeout, and continue with
  `cluster.sh wait` if it was cut off (`ocs-sandbox-cluster` skill).

The rehearsal compares two sandboxes: one at the current version with the
customer's configuration, one at the target version with the same
configuration carried over. It answers: does the configuration load, what
changed by itself, do the workloads behave the same. It produces the
evidence and the list of things to watch.

Needs the `ocs-sandbox-cluster` skill (lifecycle) and the scripts of the
`ocs-config-change` skill (export, map hosts, restore, diff). The skills
are sibling directories: `K` below is the directory that contains this
skill's directory (in the plugin: `${CLAUDE_PLUGIN_ROOT}/skills`).

## 1. Two sandboxes side by side

Single-node sandboxes can run in parallel under different names and work
dirs:

```sh
$K/ocs-sandbox-cluster/scripts/cluster.sh --workdir .ocs-sandbox/old up --name ocs-old --version 9.0.12
$K/ocs-sandbox-cluster/scripts/cluster.sh --workdir .ocs-sandbox/new up --name ocs-new --version 9.1.8
```

The 3-node cluster exists only once per host; for multi-host topics
(PEs across hosts) run the versions one after the other with
`down --wipe` in between, keeping the exports.

Security defaults differ between versions (MUNGE and TLS on from 9.1.7).
To compare like with like, start the new sandbox with the same settings as
production (`OCS_MUNGE=false OCS_TLS=false cluster.sh up ...` if production
runs without), and rehearse switching them on as a separate step.

## 2. Bring the configuration to the old version

Either the production export (`ocs-config-change`, step 1: the user runs
`export-config.sh` on production, the agent maps hosts with
`map-hosts.sh` and loads it with `restore-config.sh`), or the
configuration the user describes. Then:

```sh
S=$K/ocs-config-change/scripts
$S/export-config.sh --container ocs-old rehearsal/old
```

## 3. Carry it over to the new version

```sh
$S/export-config.sh --container ocs-new rehearsal/new-default
$S/map-hosts.sh rehearsal/old rehearsal/old-for-new ocs-old=ocs-new
$S/restore-config.sh --container ocs-new rehearsal/old-for-new
$S/export-config.sh --container ocs-new rehearsal/new
$S/diff-config.sh rehearsal/old-for-new rehearsal/new
```

- `restore-config.sh` failures are the first finding: objects or
  attribute values the new version rejects.
- The diff `old-for-new` -> `new` lists what the new version changed or
  added by itself. `new-default` shows the plain defaults of the new version
  for reference.
- `cell/bootstrap` and `version` always differ; read them for security mode
  and new bootstrap parameters, they are not restored.

Known differences between versions (9.0.12 to 9.1.8 tested) are in
`references/migration.md`; re-check them on other version pairs instead of
assuming them.

## 4. Same workload on both

Pick the workload from the user's real use (`ocs-workload-recipes`) plus
their own job scripts. Run it on both sandboxes with identical submit
commands and compare per job: accepted or rejected at submit (`qsub -w v`),
state reached, `qacct` fields `failed`, `exit_status`, `granted_pe`,
`slots`. Different scheduling order alone is not a finding; a job that
runs on one version and not on the other is.

Also run the user's automation against the new version: scripts that parse
`qstat`/`qacct` output, DRMAA clients, JSV scripts, prolog/epilog. Output
format changes break these first.

## 5. Report

Write a short report: versions, settings, configuration load result,
configuration diff with an explanation of each changed key, workload
comparison table, changed defaults the customer must decide on (security
mode, binding), and open points the sandbox cannot answer (real load,
spool size, execd upgrade on many hosts, client tools on other hosts).

## In-place upgrade, other Grid Engines, Slurm

See `references/migration.md`: the upstream upgrade tooling, loading
exports of Sun, Son of and Univa/Altair Grid Engine, and Slurm, PBS and
LSF sources.
