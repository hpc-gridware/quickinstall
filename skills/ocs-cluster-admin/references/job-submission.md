# Job submission and job information

Checked against OCS 9.1.8. Run `qsub -help` or `man qsub` in the cluster
for the installed version.

## Contents

- Submitting
- Waiting for jobs
- Arrays and dependencies
- Parallel jobs, memory and binding
- Reading job state
- Accounting, exit codes and failures

## Submitting

```sh
qsub -terse -N name -o out.log -j y job.sh         # prints only the job id
qsub -terse -b y -o /dev/null -j y hostname        # binary, no script file
qsub -terse -cwd -V job.sh                         # cwd and environment of the submitter
```

| Option | Meaning |
|---|---|
| `-b y` | Command is a binary, not a script to be copied |
| `-cwd` / `-wd DIR` | Working directory (default: home directory) |
| `-o` / `-e` / `-j y` | stdout / stderr paths, `-j y` merges them; the directory must exist on the exec host |
| `-N name` | Job name |
| `-l res=val,...` | Resource requests: `h_rt=1:00:00`, `h_vmem=4G`, `mem_free=4G`, licenses, `h=host` |
| `-q queue[@host]` | Queue; prefer resources over queue names |
| `-P project` / `-A account` | Project (policies, RQS) / free account string (accounting only) |
| `-pe name n` | Parallel job with n slots (range `4-16` allowed) |
| `-t 1-100[:step]`, `-tc 10` | Array job, at most 10 tasks at once |
| `-hold_jid id,name` | Start after the listed jobs finished |
| `-v VAR=val` / `-V` | Pass variables / the whole environment |
| `-S /bin/bash` | Interpreter for the script |
| `-r y` | Rerunnable after a host failure |
| `-now y` | Run immediately or fail; only in queues with `qtype INTERACTIVE` |
| `-w v` / `-w p` | Verify only: could the job run in an empty cluster / now; `-w v` ignores load values (any `mem_free` request fails as unknown resource), test e.g. `-l h=nosuchhost` |

Script directives: lines starting with `#$` carry the same options:

```sh
#!/bin/bash
#$ -N align
#$ -l h_rt=02:00:00,h_vmem=8G
#$ -pe smp 8
#$ -j y -o logs/
```

Default options for all jobs: `$SGE_ROOT/$SGE_CELL/common/sge_request`,
per user `~/.sge_request`, per directory `./.sge_request`. A stale
`.sge_request` in a work directory changes every job submitted from there.

## Waiting for jobs

- `qsub -sync y ...` blocks until the job ends and returns its exit code
  (works on all versions; OCS 9.1 calls it `-sync x` and deprecates `y`;
  `-sync r` waits only until the job starts). Always combine with
  `timeout`.
- Without `-sync`: `qsub -terse`, then poll
  `qstat -j <id> >/dev/null 2>&1` until it fails (job gone), with a bounded
  loop and a sleep of 5 to 30 s, then read `qacct -j <id>`.
- The `qacct` record appears within about 20 s after the job ended; retry
  for up to 60 s.
- A job that fails before it starts (for example output directory missing)
  goes to `Eqw` and stays there; `-sync` and polling loops must treat `Eqw`
  as an end state.

## Arrays and dependencies

```sh
qsub -terse -t 1-100 -tc 20 task.sh       # $SGE_TASK_ID in the script
id=$(qsub -terse prepare.sh)
qsub -terse -hold_jid "$id" run.sh
qsub -terse -t 1-100 -hold_jid_ad "$arr" post.sh   # task i waits for task i
```

`qsub -terse` prints `<id>.1-100:1` for arrays; strip with
`cut -d. -f1`.

## Parallel jobs, memory and binding

- `-pe <pe> <n>`: the PE's `allocation_rule` decides how the n slots spread
  over hosts (`qconf -sp <pe>`). `$PE_HOSTFILE` in the job lists hosts and
  slots; `$NSLOTS` the total. OCS 9.1: `-par <rule>` overrides the rule
  for one job, `-scope master|slave -par <rule>` per task type (examples in
  `ocs-workload-recipes`, `references/engineering-mpi.md`).
- Memory: `h_vmem` is a hard per-slot limit (RLIMIT_AS: allocations
  above it fail);
  `mem_free` is a scheduling request only, unless it was made consumable.
  Per-slot means a `-pe smp 8 -l h_vmem=4G` job may use 32G.
- CPU binding: OCS 9.1 uses `-btype`, `-bunit`, `-bamount`, `-bstrategy`
  and related options (`man sge_binding`); 9.0 and older Grid Engine use
  `-binding`. Check `qsub -help` before using either.
- GPUs and other named devices: RSMAP complexes, request
  `-l gpu=1`; the job gets the granted ids in `SGE_HGR_gpu`
  (`man sge_rsmap`).

## Reading job state

| State | Meaning | Next step |
|---|---|---|
| `qw` | Pending | `qalter -w p <id>` explains why it cannot run now |
| `hqw` | Held (`-hold_jid`, `qhold`) | Wait or `qrls <id>` |
| `r`, `t` | Running, transferring | |
| `Eqw` | Error before start | `qstat -j <id>` line `error reason`, fix, `qmod -cj <id>` |
| `dr` | Being deleted | Stuck: `qdel -f <id>` (manager) |
| `s` | Job suspended (`qmod -sj`) | `qmod -usj <id>` |
| `S` | Queue suspended (`qmod -sq` or subordination) | `qmod -usq q@host`, or ends with the subordination |
| `T` | Suspend threshold exceeded | Clears when the load drops |

- `qstat -u '*'` shows all users (default: only the caller).
- `qstat -j <id>` shows the full job, including `scheduling info` when the
  scheduler config has `schedd_job_info true`.
- `qstat -xml`, `qhost -xml` for machine reading; `qstat -f` for queue
  instances per host; `qhost -F` for resource values per host.

## Accounting, exit codes and failures

```sh
qacct -j <id>        # one "key value" per line
qacct -o <user> -d 1 # summary per owner, last day
qacct -P             # per project
```

| Field | Meaning |
|---|---|
| `exit_status` | Exit code of the job script; 128+n means killed by signal n (137 = SIGKILL, often a limit) |
| `failed` | 0 = ran normally; otherwise the reason the execd gave, e.g. `100 : assumedly after job` (job killed, e.g. by `h_rt`; `h_vmem` instead makes allocations fail, `failed 0` with the program's own exit status), `26 : opening input/output file` (output path missing), `27 : searching requested shell` |
| `ru_wallclock`, `cpu`, `maxvmem` | Runtime, CPU seconds, peak virtual memory |
| `granted_pe`, `slots`, `hostname`, `qname` | Where and how it ran |

A non-zero `failed` value is a setup or limit problem, not a bug in the job
script: read the execd `messages` file of that host.
