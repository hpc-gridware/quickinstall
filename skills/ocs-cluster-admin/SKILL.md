---
name: ocs-cluster-admin
description: Read and change Open Cluster Scheduler (OCS, formerly known as Sun Grid Engine / SGE) and Gridware Cluster Scheduler (GCS) configuration correctly and non-interactively with qconf - queues, host groups, parallel environments, consumable resources and licenses, resource quotas (RQS), projects, users, share tree, scheduler and global config - and submit, follow and read jobs with qsub, qstat, qacct. Includes Slurm, PBS and LSF to Grid Engine translation. Use this whenever an agent has to configure a Grid Engine cluster, write or translate job scripts, or explain qstat/qacct output, in a sandbox or inside a customer cluster as a user. A change meant for a production cluster is rehearsed first with ocs-config-change. Not for creating the test cluster itself (ocs-sandbox-cluster).
license: Apache-2.0
---

# OCS cluster administration for agents

OCS keeps its configuration in the qmaster; `qconf` is the only interface.
The Grid Engine vocabulary (qsub, qstat, qconf, qacct, qhost, qmod, qdel)
has been stable since Sun Grid Engine, but option details changed in OCS 9.
The man pages in the cluster match the installed version; your memory and
the references of this skill may not.

## Man pages

Read them without a pager and as plain text, inside the cluster (in a
sandbox through `cluster.sh exec -- '...'`):

```sh
ls $SGE_ROOT/man/man1 $SGE_ROOT/man/man5      # what exists (man -k has no index)
man -P cat sge_pe 2>/dev/null | col -b                    # whole page
man -P cat sge_pe 2>/dev/null | col -b | grep -n -A8 '^ *allocation_rule'   # one key
man -P cat qsub 2>/dev/null | col -b | grep -n -A6 '^ *-sync'               # one option
```

Commands are in section 1 (`qconf`, `qsub`, `qstat`, `qacct`, `qmod`,
`qquota`, ...), file formats in section 5 with the `sge_` prefix
(`sge_queue_conf`, `sge_pe`, `sge_complex`, `sge_resource_quota`,
`sge_conf`, `sge_sched_conf`, `sge_host_conf`, `sge_rsmap`, ...).
Before a `qconf -A*`/`-M*` with a file format or attribute you have not
used in this cluster yet, read its section 5 key. A customer cluster may
lack the man pages (the doc package is optional); then say that your
statement is not checked against the installed version.

## Rules

1. **Never use the editor forms.** `qconf -mq`, `-aq`, `-mp`, `-ap`, `-mc`,
   `-mconf`, `-msconf`, `-arqs`, `-mrqs`, `-aprj`, `-mu`, `-astree` ... open
   `$EDITOR` and hang an agent. Use one of:
   - attribute edit: `qconf -mattr <obj> <attr> <value> <name>`,
     `-aattr` (add to a list), `-rattr` (replace a list), `-dattr`
     (remove from a list);
   - file round trip: `qconf -s<obj> <name> > f`, edit `f`, `qconf -M<obj> f`
     (modify) or `qconf -A<obj> f` (add).
   The complex list has no attribute edit: `qconf -sc > f`, append a line,
   `qconf -Mc f`.
2. **Show before change, show after change.** Save `qconf -s...` output
   before the change so it can be restored; verify with `qconf -s...` and a
   job afterwards.
3. **Time-limit every call** (`timeout 60 qconf ...`); clients hang when
   munged or the qmaster is down.
4. **Parse the stable forms.** `qstat -xml`, `qhost -xml`, `qacct -j`
   (one `key value` per line), `qsub -terse` (prints only the job id),
   `qconf -s<obj>` (one `key value` per line). Do not parse column positions
   of `qstat` or `qhost` tables.
5. **Deleting is for objects you created.** `qconf -d*`, `qdel -u '*'` and
   `qmod -d` on someone else's cluster need the user's go-ahead.
6. **Inside a customer cluster** an agent is a normal user: submit, query and
   delete its own jobs; configuration changes go through the cluster admins.
   Rehearse a production change in a sandbox with the `ocs-config-change`
   skill and hand over its report.

## Object model in one screen

| Object | Show / list | Change (non-interactive) | Man page |
|---|---|---|---|
| Global and host config | `qconf -sconf [host]` | file named `global` or `<host>`: `qconf -Mconf global`, `qconf -Mconf <host>` | `sge_conf` |
| Scheduler config | `qconf -ssconf` | `qconf -Msconf f` | `sge_sched_conf` |
| Cluster queue | `qconf -sql`, `-sq q` | `-mattr queue ...`, `-Aq f`, `-Mq f`, `-dq q` | `sge_queue_conf` |
| Host group | `qconf -shgrpl`, `-shgrp @g` | `-aattr hostgroup hostlist h @g`, `-Ahgrp f` | `sge_hostgroup` |
| Exec host | `qconf -sel`, `-se h` | `-mattr exechost complex_values x=1 h`, `-Ae f` | `sge_host_conf` |
| Admin / submit host | `qconf -sh`, `-ss` | `-ah h`, `-as h` | `qconf` |
| Parallel environment | `qconf -spl`, `-sp pe` | `-Ap f`, `-Mp f`; attach: `-aattr queue pe_list pe q` | `sge_pe` |
| Complex (resource) | `qconf -sc` | `-sc > f`, edit, `-Mc f` | `sge_complex` |
| Resource quota | `qconf -srqsl`, `-srqs n` | `-Arqs f`, `-Mrqs f n`, `-drqs n` | `sge_resource_quota` |
| Project | `qconf -sprjl`, `-sprj p` | `-Aprj f`, `-Mprj f` | `sge_project` |
| User (share tree, functional) | `qconf -suserl`, `-suser u` | `-Auser f`, `-Muser f` | `sge_user` |
| Access list (ACL, department) | `qconf -sul`, `-su l` | `qconf -au user list` | `sge_access_list` |
| Manager / operator | `qconf -sm`, `-so` | `-am u`, `-ao u` | `qconf` |
| Share tree | `qconf -sstree` | `-Astree f`, `-Mstree f` | `sge_share_tree` |
| Calendar | `qconf -scall`, `-scal c` | `-Acal f` | `sge_calendar_conf` |
| Checkpointing | `qconf -sckptl`, `-sckpt c` | `-Ackpt f` | `sge_checkpoint` |

Templates for each object, with the minimal fields: `references/qconf-objects.md`.

## Common tasks

- **Consumable license** (for example 4 VCS licenses, limited per user):
  complex line `vcs_lic vcs_lic INT <= YES YES 0 0`, global value
  `qconf -mattr exechost complex_values vcs_lic=4 global`, quota via RQS,
  job requests `-l vcs_lic=1`. Worked example in `references/qconf-objects.md`.
- **Parallel environment**: add with `-Ap`, attach to a queue with
  `-aattr queue pe_list <pe> all.q`; `allocation_rule` decides how slots
  spread (`$fill_up`, `$round_robin`, `$pe_slots` = one host, or a number per
  host).
- **Slots**: `qconf -mattr queue slots 4 all.q` sets the queue default;
  host overrides (`slots 4,[node1=14]`) stay and win. One host:
  `qconf -mattr queue slots 4 all.q@node1`. Check with `qconf -sq all.q`.
- **Runtime limit for a queue**: `qconf -mattr queue h_rt 01:00:00 all.q`.
- **Disable / enable a queue instance**: `qmod -d all.q@host`,
  `qmod -e all.q@host`. Clear an error state: `qmod -c all.q@host`.

## Jobs

`references/job-submission.md`: submit options, arrays, dependencies,
parallel jobs, binding, resource requests, waiting for jobs, reading
`qstat -j` and `qacct`, exit codes and failure codes.

Coming from Slurm, PBS or LSF: `references/slurm-to-ocs.md`. Do not pass
Slurm options to `qsub`. If the cluster has slurm-shim (`slurm.q` in
`qstat -f`), `sbatch`, `squeue`, `scancel`, `sacct` work as well; they map
onto OCS jobs.

## GCS

Gridware Cluster Scheduler is OCS plus commercial extensions (for example
RBAC and multi-tenancy, extended accounting). All of the above applies. For
RBAC rules use the `gcs-rbac` skill if it is installed.
