# qconf objects: templates and worked examples

Every object can be shown with `qconf -s<obj> <name>`; that output is also
the file format for `-A<obj>` (add) and `-M<obj>` (modify). The safest way
to create an object is to copy an existing one and change it:

```sh
qconf -sp make | sed 's/^pe_name .*/pe_name mpi/' > /tmp/pe && qconf -Ap /tmp/pe
```

Field meanings: `man sge_<object>` in the cluster (page names in SKILL.md).

## Contents

- Complex (resource) entries
- Consumable license with a per-user limit (worked example)
- Resource quota sets
- Parallel environments
- Queues
- Host groups and exec hosts
- Projects and users
- Scheduler and global configuration

## Complex (resource) entries

`qconf -sc` lists all entries, one per line:

```
#name     shortcut  type  relop  requestable  consumable  default  urgency
vcs_lic   vcs_lic   INT   <=     YES          YES         0        0
```

- `type`: `INT`, `DOUBLE`, `MEMORY`, `BOOL`, `STRING`, `RESTRING`, `HOST`,
  `TIME`, `CSTRING`, `RSMAP` (resource map of named ids, for example GPUs;
  `man sge_rsmap`).
- `consumable` (numeric types, `BOOL` with relop `EXCL` for exclusive
  hosts, and `RSMAP`): `YES` (per slot), `JOB` (per job), `HOST` (per
  host), `NO`.
- Add: `qconf -sc > /tmp/c`, append the line, `qconf -Mc /tmp/c`. Remove:
  delete the line and `-Mc` again; fails while a queue, host or RQS still
  references the entry.
- A consumable needs a capacity somewhere: global
  (`qconf -mattr exechost complex_values name=N global`), per host
  (`... complex_values name=N <host>`) or per queue
  (`qconf -mattr queue complex_values name=N <queue>`).

## Consumable license with a per-user limit (worked example)

Four VCS licenses cluster-wide, at most two per user (tested on 9.1.8):

```sh
qconf -sc > /tmp/c && echo "vcs_lic vcs_lic INT <= YES YES 0 0" >> /tmp/c && qconf -Mc /tmp/c
qconf -mattr exechost complex_values vcs_lic=4 global
cat > /tmp/rqs <<'EOF'
{
   name         vcs_per_user
   description  "at most 2 VCS licenses per user"
   enabled      TRUE
   limit        users {*} to vcs_lic=2
}
EOF
qconf -Arqs /tmp/rqs
```

Jobs request `qsub -l vcs_lic=1 ...`. With three such jobs of one user, two
run and the third stays `qw`; `qalter -w p <id>` explains:
`exceeds limit "root/////" in rule "vcs_per_user/1"`.

Licenses served by a license manager (FlexLM) are usually fed by a load
sensor that reports free tokens; the sandbox cannot test that part.

## Resource quota sets

```
{
   name         <name>
   description  "<text>"
   enabled      TRUE
   limit        users {*} queues all.q to slots=4
   limit        projects eda hosts {@allhosts} to vcs_lic=10
}
```

- Filters: `users`, `projects`, `pes`, `queues`, `hosts`; a list in `{}`
  means "per element" (each user gets the limit), without braces the limit
  is shared by the whole list. `!` negates, `@group` and `*` work.
- The first matching `limit` line of a set wins; all sets apply.
- Add `qconf -Arqs f`, modify `qconf -Mrqs f <name>`, delete
  `qconf -drqs <name>`.

## Parallel environments

Fields that matter (`man sge_pe`):

| Field | Meaning |
|---|---|
| `slots` | Total slots for all jobs in this PE |
| `allocation_rule` | `$pe_slots` (all on one host), `$fill_up` (fill hosts one after the other), `$round_robin` (spread), or a number (that many per host) |
| `control_slaves` | `TRUE` for tight integration (MPI started with `qrsh -inherit`) |
| `job_is_first_task` | `FALSE` if the job script itself does no work (typical MPI) |
| `start_proc_args` / `stop_proc_args` | Setup scripts, usually `NONE` with modern MPIs |

A PE is only usable in queues that list it:
`qconf -aattr queue pe_list mpi all.q`. Jobs: `qsub -pe mpi 8 ...`, a range
`-pe mpi 4-16` lets the scheduler pick.

## Queues

`qconf -sq all.q` shows defaults plus host overrides in brackets, for
example `slots 10,[node1=14]`. Common changes:

```sh
qconf -mattr queue slots 4 all.q               # default; overrides stay
qconf -mattr queue slots 4 all.q@node1         # one host
qconf -mattr queue h_rt 08:00:00 all.q         # hard runtime limit
qconf -mattr queue load_thresholds np_load_avg=1.5 all.q
qconf -aattr queue pe_list mpi all.q
qconf -aattr queue user_lists eda_users all.q  # only these users
qconf -sq all.q | sed 's/^qname .*/qname short.q/' > /tmp/q && qconf -Aq /tmp/q
```

Queue states: `qstat -f -explain aAEc`. `qmod -d/-e q@host` disables and
enables, `qmod -c q@host` clears an error state.

## Host groups and exec hosts

```sh
qconf -shgrp @allhosts
qconf -aattr hostgroup hostlist node4 @allhosts
printf 'group_name @gpu\nhostlist node3 node4\n' > /tmp/hg && qconf -Ahgrp /tmp/hg
qconf -se node1                                # load, complex_values
qconf -mattr exechost complex_values gpu=2 node1
```

A new exec host needs to be an admin host (`qconf -ah`) before its execd is
installed; in the sandbox that is handled by the startup scripts.

## Projects and users

```sh
printf 'name eda\noticket 0\nfshare 100\nacl NONE\nxacl NONE\n' > /tmp/p && qconf -Aprj /tmp/p
qconf -au alice eda_users                      # add user to access list
qsub -P eda ...                                # job in project
```

Projects are used for accounting (`qacct -P`), share tree / functional
policy and RQS limits. `qconf -mattr queue projects eda all.q` only
restricts that queue to the project. To require a project for every job,
set `enforce_project true` in the global configuration (`qconf -sconf`).

## Scheduler and global configuration

```sh
qconf -ssconf > /tmp/s     # edit, then
qconf -Msconf /tmp/s
qconf -sconf > /tmp/global # global configuration, edit, then
qconf -Mconf /tmp/global
```

`qconf -Mconf` takes the configuration name from the file name, so save the
global configuration as a file called `global` (for a host: the host name).
Useful scheduler settings for testing: `schedd_job_info true` (pending
reasons in `qstat -j`), `schedule_interval 0:0:5`. In the global
configuration: `max_jobs`, `max_u_jobs`, `execd_params`,
`auto_user_delete_time`.
