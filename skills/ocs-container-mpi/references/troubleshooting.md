# Troubleshooting multi-node MPI containers

Everything here was seen with OCS 9.1.9 and Apptainer 1.6.1, unless marked.

| Symptom | Cause | Fix |
|---|---|---|
| Job stays in `qw` with `-q container.q` | the queue takes only jobs which request its resource | add `-l container` |
| Some of several identical parallel jobs run in `container.q` without asking, and fail | scheduler problem CS-3735, seen in 9.1.9 | `-q all.q`, or the queue they belong to |
| Some of several identical container jobs run in another queue, `mpirun` or the program is not found | the same problem, other queue order | `-l container -q container.q` |
| Jobs without a container fail in `container.q` | the queue was added without the FORCED resource | undo and run `scripts/setup-container-queue.sh` again, SKILL.md section 2 |
| `container queue: submit with -v OCS_IMAGE=...` | variable missing, file not readable on that node, or `$HOME` in a `#$ -v` line | full path on shared storage |
| `container queue: do not submit from /` | binding `/` would hide the image, and the job would silently run on the host system | submit from another directory |
| `can't open shared library libmunge.so.2` | the image has no MUNGE library and the host's was not lent | use the container queue or `mpi_qrsh.sh`; check the libraries of the host, see below |
| `GLIBC_2.33 not found` | the image is older than the lent host libraries | newer image, or the ssh way |
| `a shared library is likely missing in the image` | image without glibc (Alpine) | ssh way |
| `execution daemon on host ... didn't accept task` right at the start | full host names forced on Open MPI 4, see below | `OMPI_MCA_orte_keep_fqdn_hostnames=0` |
| `ORTE was unable to reliably start one or more daemons` | general message; the cause is in the lines above it | fix that cause |
| `mount source ... active_jobs/... doesn't exist` | a spool path of the first node was handed to the others | do not put `$SGE_JOB_SPOOL_DIR` into `APPTAINER_BIND` in a script; `mpi_qrsh.sh` copies the host file |
| `stat .../job_scripts/<id>: no such file` | the directory of the job script is not bound | use the current `container_starter.sh` |
| All processes on one node, more than requested | Open MPI without Grid Engine support, starter method without the list of nodes | current `container_starter.sh`, SKILL.md section 2 |
| Program finds no GPU | not requested, no driver on the host, or the resource map has another name | `-l NVIDIA_GPUS=1`; `container_gpu.conf`, SKILL.md section 5 |
| Second node uses the wrong GPU | `CUDA_VISIBLE_DEVICES` of the first node handed over by Open MPI | container queue with `gpu_env.sh` |
| `the ids of ... must be numbers` | ids like `gpu0` in the resource map | use the numbers of the GPUs |
| `request either ... or ..., not both` | NVIDIA and AMD GPUs in one job | request one of them |
| Only one record in `qacct`, processes in `user.slice` | Open MPI used ssh | `ompi_info \| grep gridengine` in the image; not `mpi_ssh.sh` |
| `Host key verification failed` (ssh way) | the container uses only `~/.ssh/known_hosts` | `ssh-keyscan`, see SKILL.md |
| Application not found on the other nodes | it sets its environment in a script (OpenFOAM) | `mpirun -x PATH -x LD_LIBRARY_PATH ...` |
| Two jobs on one node are slow | both bound to the same cores | `-bamount 1 -bunit C` |
| MPI processes left after `qdel` | host without systemd: each process has its own process group. `ENABLE_ADDGRP_KILL=true` cleans the first node only | hosts with systemd and `ENABLE_SYSTEMD` not switched off |
| Job ends at once with exit status 137 on all nodes | memory limit (`h_rss`) reached | higher limit |

## Host names with TLS

OCS 9.1.9 accepts short host names in `qrsh -inherit` with TLS. Up to 9.1.8
full names are needed according to the Google Cluster Toolkit module (not
tested here); that module sets `OMPI_MCA_orte_keep_fqdn_hostnames=1` in
`$SGE_ROOT/$SGE_CELL/common/sge_request`. On 9.1.9 this breaks Open MPI 4, also
without containers, where `hostname` prints the short name: Open MPI does not
recognise its own host. The files in `assets/` set 0. On 9.1.8 or older with TLS
test both values.

## Libraries of the host

`host_env.sh` finds the libraries with `ldconfig` on each host and lends only
those which `security_mode` needs. If `qrsh` misses one, check the host:
`/sbin/ldconfig -p | grep -E 'libmunge.so.2|libssl.so|libcrypto.so'`. On openSUSE
Leap 15.6 hosts (not tested) `libcrypto.so.3` also needs `libjitterentropy.so.3`,
which is not lent.

## Exit status of qconf -Ace

`qconf -Ace` of 9.1.9 can exit with 1 although it added the resource. The setup
script checks the result with `qconf -sc` instead.

## Building images

- Never build or clean up in `/tmp` inside `%post`: it is the `/tmp` of the
  host. Two builds on one host deleted each other's files; the symptom was
  `install: cannot stat ...` during `make install`. Use a directory of the image
  such as `/opt/build`.
- A build that was deleted with `qdel` leaves its temporary directory behind.
- `newuidmap` errors in Docker nodes: `chmod u+s` on `newuidmap` and `newgidmap`.

## Misleading test results

- Output files are appended to. Use a new name for every retry; on NFS a file
  that was deleted and created again can stay invisible for some seconds.
- Docker on macOS: after overwriting a file in the shared directory, a
  container can still see the old size and copy a cut-off file. A starter
  method cut off this way ends with exit status 0 and no output. Compare
  checksums in the container.

## Tested applications (container queue, 6 processes on 3 nodes)

Test program with own builds of Open MPI 4.1.8 and 5.0.11; OpenFOAM 2512
(`docker://opencfd/openfoam-default:2512`, unmodified); LAMMPS and GROMACS from
`assets/apps.def` (`lmp`, `gmx_mpi`). The ssh way also with Ubuntu 20.04 and
Alpine 3.20 and their own Open MPI packages.
