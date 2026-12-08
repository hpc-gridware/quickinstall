---
name: ocs-config-change
description: Rehearse an Open Cluster Scheduler (OCS, formerly known as Sun Grid Engine / SGE) or Gridware Cluster Scheduler configuration change in a disposable sandbox cluster before it goes to production - snapshot, apply with qconf, test with jobs, diff, roll back and write a change report with rollback commands. Also imports a read-only export of a production configuration into the sandbox. Use this whenever the user wants to test, review, diff, document or roll back a Grid Engine configuration change (queues, slots, limits, PEs, complexes, resource quotas, scheduler settings), asks "what happens if I change X", or wants change management evidence - and also when someone asks to change a production Grid Engine cluster directly, because the change is rehearsed here first and handed over as a report. Never applies changes to production itself.
license: Apache-2.0
---

# Configuration change rehearsal

Rules that always apply:

- The agent changes only the sandbox. Production is touched at most by a
  human (or a separate, approved session) running the read-only
  `scripts/export-config.sh` there. The result is a change report the
  cluster admins apply themselves.
- `scripts/restore-config.sh` DELETES every queue, PE, quota, host group,
  project, user and manager that is not in the snapshot. It runs only
  against a sandbox node created by `cluster.sh` and refuses any other
  container. Never offer it as a production rollback.
- The scripts are in this skill's `scripts/` directory; run them with that
  path. Exit 0 means success, 1 failure (read the `FAIL` line), 2 usage;
  `diff-config.sh` exits 1 when the exports differ, which is the expected
  result after a change.

Needs a running sandbox (`ocs-sandbox-cluster` skill) and the qconf rules
from `ocs-cluster-admin` (no editor forms, time-limited calls). `NODE`
below is the sandbox master: the `master=` value of `cluster.sh status`
(`ocs-sandbox` by default for 1 node, `ocs-master` for 3 nodes). Keep all
snapshots of one change in `C=.ocs-sandbox/changes/<name>`.

## 1. Baseline

Optional, to rehearse against the production configuration: ask the user to
run on the production master or an admin host, with the OCS environment
loaded:

```sh
export-config.sh /tmp/prod-config   # read-only: only qconf -s...
```

and to hand over the directory. The export leaves out accounting and
credential files but still holds host, user, project and path names of the
site; the user decides whether it may leave the site. Then adapt a copy of it to the sandbox:

- map production hosts onto sandbox hosts (host groups, queue overrides
  like `[node17=8]`, quotas, per-host files):
  `scripts/map-hosts.sh /tmp/prod-config prod-in node17=ocs-worker1 node18=ocs-worker2`.
  Remove or map the remaining hosts; `restore-config.sh` skips
  `execution/` and `configurations/` files of hosts the sandbox does not
  have, but host groups and queues naming unknown hosts are rejected;
- users, ACL entries and projects must exist as names only; jobs run as
  `gridware` or root in the sandbox;
- load sensors, prolog/epilog, starter methods and JSV scripts referenced
  by path do not exist in the sandbox: replace them with `NONE` or a stub
  script and note that in the report;
- then `scripts/restore-config.sh --container NODE <copy>`.

Record the baseline:

```sh
scripts/export-config.sh --container NODE $C/before
```

## 2. Acceptance workload before the change

Agree with the user on two to five jobs that show what the change is for
(for example a job that must now be rejected, a PE job that must now spread
over hosts). Run them, record job ids, `qstat -j` reasons and `qacct`
results. Use the `ocs-workload-recipes` skill for domain workloads.

## 3. Apply the change

With `qconf -mattr/-aattr/-rattr/-dattr` or the file round trip
(`qconf -s... > f`, edit, `qconf -M... f`). Check every attribute you change
in its section 5 man page in the sandbox (`ocs-cluster-admin`, "Man
pages"); the sandbox should run the production version. Keep every command
you run, in order: they become the change script of the report.

## 4. Test and diff

Run the same workload again, then:

```sh
scripts/export-config.sh --container NODE $C/after
scripts/diff-config.sh $C/before $C/after
```

The diff must show the intended change and nothing else. Unexpected lines
(for example a second queue that changed as well)
are findings for the report.

## 5. Prove the rollback

```sh
scripts/restore-config.sh --container NODE $C/before
scripts/export-config.sh --container NODE $C/rolled-back
scripts/diff-config.sh $C/before $C/rolled-back
```

`PASS  no configuration differences` is the rollback proof. Write the
rollback for production as explicit `qconf` commands (the reverse of step
3), never as "run restore-config.sh".

## 6. Change report

Fill in `assets/change-report.md`: change, reason, commands, diff, test
results before and after, rollback commands and rollback proof, risks
(running jobs, reservations, host-specific overrides, things the sandbox
could not test such as real load sensors, licenses, user names). For an
independent check use the `ocs-change-reviewer` subagent if available.

## Notes

- Not covered by export and restore: jobs, advance reservations, admin and
  submit host lists, the cell files (`bootstrap`, `act_qmaster`), and files
  outside OCS (JSV scripts, load sensors). The upstream `load_config.sh`
  cannot replace `restore-config.sh`: it aborts at the first object that
  already exists.
