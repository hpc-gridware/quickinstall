# Troubleshooting a sandbox cluster

Run checks through `cluster.sh exec -- '<cmd>'` (time-limited, OCS
environment loaded). Fix one thing, then run `cluster.sh wait` again.

## Contents

- Jobs and scheduling
- Hosts and queues
- Authentication (MUNGE, TLS)
- Installation and containers
- Logs

## Jobs and scheduling

| Symptom | Check | Fix |
|---|---|---|
| Jobs stay in `qw`, hosts are free, often after the host slept | `qstat -j <id>` shows no `scheduling info`; `qping -info $(cat $SGE_ROOT/$SGE_CELL/common/act_qmaster) 6444 qmaster 1` | `qconf -kt scheduler; qconf -at scheduler` |
| Jobs stay in `qw` with a reason | `qstat -j <id>` (`scheduling info:` lines; if missing: `qconf -ssconf > f`, set `schedd_job_info true` in `f`, `qconf -Msconf f`) | Fix the request: wrong `-l` resource, `-pe` not attached to the queue, `-q` that does not exist, RQS limit |
| Job in `Eqw` | `qstat -j <id>` line `error reason`; common: output dir missing or not writable, unknown user on the exec host, script with CRLF | Fix the cause, then `qmod -cj <id>` |
| Job ends at once with `failed` in `qacct` | `qacct -j <id>` fields `failed` and `exit_status` | `failed 100` with `exit_status 137`: killed at its `h_rt` limit; over `h_vmem` the program itself fails to allocate memory (`failed 0`, non-zero `exit_status`); other `failed` values: setup problem, see execd messages |
| `qacct: error: job id N not found` right after the job | The record appears within about 20 s | Retry for up to 60 s |
| `qsub -sync y` never returns | Job in `qw` (see above) or the qmaster is down | Always run it with `timeout` |
| `sbatch` fails | `qstat -f` shows `slurm.q`? `docker logs <master>` slurm-shim lines | slurm-shim install is a warning only; without `slurm.q` there are no Slurm commands |

## Hosts and queues

| Symptom | Check | Fix |
|---|---|---|
| Worker in `qhost` but no `all.q@<worker>` | `qconf -shgrp @allhosts`; worker log (`docker logs ocs-worker1`) shows "not in @allhosts" | `qconf -aattr hostgroup hostlist <worker> @allhosts` |
| `qhost` shows `-` for load of a host | execd down: `cluster.sh exec --node <host> -- 'pgrep -a sge_execd'` | `cluster.sh exec --node <host> -- '$SGE_ROOT/$SGE_CELL/common/sgeexecd start'` |
| Queue instance state `au` / `E` / `d` | `qstat -f -explain aAEc` | `u`: execd unreachable (see above); `E`: `qmod -c <q>@<host>` after fixing the cause; `d`: `qmod -e <q>@<host>` |
| Host architecture `UNSUPPORTED` | `$SGE_ROOT/util/arch` in the node | Rebuild: the installer patches `util/arch`; report it to the user if it persists |
| `slurm.q` on a worker has 10 slots instead of the core count | `qconf -sq slurm.q` | Known race (quickinstall todo 010): `qconf -mattr queue slots <n> slurm.q@<host>` |

## Authentication (MUNGE, TLS)

| Symptom | Check | Fix |
|---|---|---|
| Every client call hangs | `pgrep munged` in the node; `grep security_mode $SGE_ROOT/$SGE_CELL/common/bootstrap` | `/usr/local/sbin/start-munged` (as root) in the node |
| `munge` encode/decode errors in messages | `/var/log/munge/munged.log`; all nodes must share `/etc/munge/munge.key` | 3-node: the key lives in the `munge-key` volume; if it differs, `down --wipe` and `up` |
| `security_mode` is not what the user asked for | Settings act only on the first start | `down --wipe`, then `up` with the right `OCS_MUNGE` / `OCS_TLS` |

## Installation and containers

| Symptom | Check | Fix |
|---|---|---|
| `up` says a container belongs to another project | `docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' ocs-master` | Not yours: tell the user, do not remove it |
| `up` says a network uses 10.100.0.0/16 | `docker network ls`, `docker network inspect <net>` | Only one 3-node cluster per host; use `--nodes 1` or ask the user to stop the other one |
| `up` says the work dir holds a sandbox created with other options | The `up ...` options in the message | Run `up` without options, or use another `--workdir`; `down --wipe` only if the user agrees to lose the installation |
| `up` says `cluster/` was not created by cluster.sh | The work dir contains someone else's `cluster/` directory | Use another `--workdir`; do not delete it |
| `up` or `wait` was cut off by the tool timeout | `cluster.sh status` | `cluster.sh wait` continues; run it in the background |
| `wait` times out | `docker logs <master> \| tail -50` | Download problems: retry later or use `--package-dir`; `Error: Unable to find a match: screen` is harmless |
| Container exited | `docker logs <node>` | Fix the cause, `cluster.sh up` again |
| Disk full during build | `docker system df` | Tell the user; never prune images or volumes you did not create |
| Duplicate lines in `/etc/hosts` after restarts | Harmless, the startup appends on every start | None |
| Old `.sge_request` or job files in `cluster/data` | `ls -la` of the work dir's `cluster/data` | Remove files you created |

## Logs

| What | Where |
|---|---|
| Installation, startup | `docker logs <node>` |
| qmaster | `$SGE_ROOT/$SGE_CELL/spool/master/messages` |
| execd | `$SGE_ROOT/$SGE_CELL/spool/execd/<host>/messages` |
| Job errors | `qstat -j <id>` (`error reason`), `qacct -j <id>` (`failed`, `exit_status`) |
| MUNGE | `/var/log/munge/munged.log` |
