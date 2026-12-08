# Slurm, PBS and LSF to OCS

Use this to translate job scripts and admin habits. Do not mix: `qsub` does
not accept Slurm or PBS options (`qsub` of PBS has the same name but other
flags). If the cluster runs slurm-shim (`slurm.q` in `qstat -f`), `sbatch`,
`srun`, `squeue`, `scancel`, `sacct`, `sinfo` exist and submit OCS jobs;
translate anyway when the goal is a native OCS workflow.

## Commands

| Task | Slurm | PBS Pro | LSF | OCS |
|---|---|---|---|---|
| Submit batch job | `sbatch job.sh` | `qsub job.sh` | `bsub < job.sh` | `qsub job.sh` |
| Interactive | `srun --pty bash` | `qsub -I` | `bsub -Is bash` | `qrsh` (or `qlogin`) |
| Run a command | `srun cmd` | - | `bsub cmd` | `qsub -b y cmd` / `qrsh cmd` |
| Job list | `squeue` | `qstat` | `bjobs` | `qstat` (`-u '*'` for all) |
| Job details | `scontrol show job ID` | `qstat -f ID` | `bjobs -l ID` | `qstat -j ID` |
| Why pending | `squeue --start`, Reason column | `qstat -f` comment | `bjobs -p` | `qalter -w p ID` |
| Cancel | `scancel ID` | `qdel ID` | `bkill ID` | `qdel ID` |
| Hold / release | `scontrol hold/release ID` | `qhold/qrls ID` | `bstop/bresume` | `qhold ID` / `qrls ID` |
| Modify pending job | `scontrol update job ID ...` | `qalter` | `bmod` | `qalter ... ID` |
| Accounting | `sacct -j ID` | `tracejob ID` | `bhist -l ID` | `qacct -j ID` |
| Nodes | `sinfo`, `scontrol show node` | `pbsnodes -a` | `bhosts`, `lshosts` | `qhost`, `qhost -F`, `qconf -se host` |
| Partitions / queues | `sinfo -s`, `scontrol show partition` | `qstat -Q` | `bqueues` | `qstat -g c`, `qconf -sq q` |
| Configuration | `slurm.conf`, `scontrol reconfigure` | `qmgr` | `lsb.*` files, `badmin reconfig` | `qconf` (live, no restart) |

## Job options

| Meaning | Slurm `#SBATCH` | PBS Pro `#PBS` | LSF `#BSUB` | OCS `#$` |
|---|---|---|---|---|
| Name | `-J name` | `-N name` | `-J name` | `-N name` |
| Output / error | `-o f` / `-e f` | `-o f` / `-e f` | `-o f` / `-e f` | `-o f` / `-e f`, `-j y` merge |
| Working dir | `-D dir` (default: submit dir) | - (`cd $PBS_O_WORKDIR`) | `-cwd dir` | `-wd dir` or `-cwd` (default: home!) |
| Wall time | `-t 01:00:00` | `-l walltime=01:00:00` | `-W 60` | `-l h_rt=01:00:00` |
| Memory | `--mem=8G` (per node), `--mem-per-cpu=2G` | `-l mem=8gb` | `-M 8G`, `-R "rusage[mem=8G]"` | `-l h_vmem=2G` (per slot), `-l mem_free=8G` (scheduling) |
| Cores on one node | `-c 8` / `--ntasks=8 --nodes=1` | `-l select=1:ncpus=8` | `-n 8 -R "span[hosts=1]"` | `-pe smp 8` (PE with `$pe_slots`) |
| MPI over nodes | `-N 4 --ntasks-per-node=16` | `-l select=4:ncpus=16:mpiprocs=16` | `-n 64 -R "span[ptile=16]"` | `-pe mpi 64` (PE with `allocation_rule 16`) |
| Queue / partition | `-p part` | `-q queue` | `-q queue` | `-q queue` (or a resource) |
| Account / project | `-A acct` | `-A acct` | `-P proj` | `-P project` (policy), `-A text` (label) |
| Array | `--array=1-100%10` | `-J 1-100` | `-J "name[1-100]%10"` | `-t 1-100 -tc 10` |
| Array index variable | `$SLURM_ARRAY_TASK_ID` | `$PBS_ARRAY_INDEX` | `$LSB_JOBINDEX` | `$SGE_TASK_ID` |
| Dependency | `-d afterok:ID` | `-W depend=afterok:ID` | `-w "done(ID)"` | `-hold_jid ID` (after end, not only success) |
| GPUs | `--gres=gpu:2` | `-l ngpus=2` | `-gpu "num=2"` | `-l gpu=2` (RSMAP complex named by the admin) |
| Licenses | `-L lic:1` | `-l lic=1` | `-R "rusage[lic=1]"` | `-l lic=1` (consumable complex) |
| Exclusive node | `--exclusive` | `-l place=excl` | `-x` | `-l exclusive=true` (if the admin defined it) |
| Environment | `--export=ALL` (default) | `-V` | (default) | `-V` (not default) |
| Hold until | `--begin=time` | `-a time` | `-b time` | `-a [[CC]YY]MMDDhhmm` |

Torque scripts differ from PBS Pro: arrays `-t 1-100` with
`$PBS_ARRAYID`, working dir `-d dir`, cores `-l nodes=4:ppn=16`, exclusive
`-l naccesspolicy=singlejob` (Moab).

Job environment: `$SLURM_JOB_ID` -> `$JOB_ID`, `$SLURM_NTASKS` ->
`$NSLOTS`, `$SLURM_JOB_NODELIST` -> `$PE_HOSTFILE` (file: host, slots,
queue, processors), `$SLURM_SUBMIT_DIR` -> `$SGE_O_WORKDIR`. OCS creates a
per-job scratch dir in `$TMPDIR`; Slurm sets no per-job `TMPDIR` by
default.

## Differences that cause wrong translations

- **Working directory**: OCS starts jobs in the home directory unless
  `-cwd` or `-wd` is given; Slurm uses the submit directory.
- **Environment**: Slurm exports the submit environment by default, OCS
  does not (`-V` or `-v VAR`).
- **Memory**: `h_vmem` is per slot and a hard limit on virtual memory;
  multiply by slots when translating per-node memory.
- **Dependencies**: `-hold_jid` releases after the job ended, whatever its
  exit status; for "only on success" let the first job exit with status
  100 or check the result in the dependent job. Exit 100 puts the job
  itself into `Eqw`, so its dependents keep waiting; if that job is
  `qdel`-ed, its `-hold_jid` dependents become eligible and run.
- **Parallel jobs**: OCS has no `--nodes`/`--ntasks-per-node` pair; the
  PE's `allocation_rule` decides the layout. Ask the admin which PEs exist
  (`qconf -spl`).
- **Partitions vs queues**: an OCS queue spans hosts; one job runs in queue
  instances (`queue@host`). Selecting by resource (`-l`) is preferred over
  naming queues.
- **Accounting delay**: the `qacct` record appears within about 20 s after
  the job ended; retry for up to 60 s.
