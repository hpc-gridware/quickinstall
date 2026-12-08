# Generic HPC workloads

Building blocks for any acceptance test: arrays, dependencies, limits,
resource requests. All commands need only the base images.

## Arrays and throughput

```sh
qsub -terse -t 1-50 -tc 10 -b y -o /dev/null -j y sleep 5
```

Check: all 50 tasks in `qacct -j <id>` with `failed 0`; never more than 10
running at once (`qstat -s r` while it runs).

## Dependencies (workflow chain)

```sh
a=$(qsub -terse -b y -o /dev/null -j y sleep 10)
b=$(qsub -terse -hold_jid "$a" -b y -o /dev/null -j y sleep 5)
c=$(qsub -terse -hold_jid "$b" -b y -o /dev/null -j y true)
```

Check: `qacct -j` start time of each job is after the end time of the
previous one. A job exiting with code 100 goes to `Eqw` itself and keeps
its dependents waiting; if it is `qdel`-ed, its `-hold_jid` dependents
become eligible and run.

## Limits

```sh
qsub -terse -b y -l h_rt=0:0:5 -o /dev/null -j y sleep 60      # killed by h_rt
qsub -terse -b y -l h_vmem=50M -o vmem.out -j y \
     "python3 -c 'x = bytearray(200000000)'"                    # stopped by h_vmem
```

Check: for h_rt `qacct -j <id>` shows `failed 100 : assumedly after job`
and `exit_status 137`. h_vmem sets RLIMIT_AS: the allocation fails, the
program exits on its own (`MemoryError` in `vmem.out`), `qacct` shows
`failed 0` and the program's exit status (1 for python3). With `-b y` the
command line is passed through a shell, so quote it as one argument.

## Resource requests and placement

```sh
qsub -terse -b y -l h=ocs-worker1 -o /dev/null -j y hostname   # host
qsub -terse -b y -q all.q@ocs-worker2 -o /dev/null -j y hostname
qsub -terse -w v -l h=nosuchhost -b y true                       # verify: must be rejected
```

`-w v` checks against an empty cluster and does not evaluate load values:
any `mem_free` request fails there as "unknown resource", whatever its size.
Use `-w p` for requests on load values.

## GPUs (RSMAP)

The sandbox has no GPUs, but the scheduling side can be tested with an
RSMAP complex and fake device ids:

```sh
qconf -sc > /tmp/c && echo "gpu gpu RSMAP <= YES HOST 0 0" >> /tmp/c && qconf -Mc /tmp/c
qconf -mattr exechost complex_values 'gpu=2(gpu0 gpu1)' ocs-worker1
qsub -terse -l gpu=1 -o gpu.out -j y -b y 'echo $SGE_HGR_gpu'
```

Check `man sge_rsmap` for the exact `complex_values` syntax of the
installed version; the job output shows the granted id.

## Restart and resilience

- `qmod -d all.q@ocs-worker1` while jobs run: running jobs continue, new
  ones go elsewhere.
- `docker restart ocs-worker1` (3-node): the execd comes back
  (`cluster.sh wait`), rerunnable jobs (`-r y`) are rescheduled.
