---
name: ocs-container-mpi
description: Run multi-node MPI jobs from Apptainer (formerly Singularity) container images on Open Cluster Scheduler (OCS, formerly known as Sun Grid Engine / SGE) and Gridware Cluster Scheduler (GCS), with mpirun inside the image and no MPI on the hosts. Covers the admin setup (container queue with a starter method), user job scripts, tight integration with qrsh, the ssh fallback for old images, building Open MPI 4 and 5 images, MUNGE and TLS, data directories and troubleshooting. Use this whenever the user wants to run containers, Apptainer, Singularity or .sif images on a Grid Engine cluster, or an mpirun in a container fails, hangs, stays on one node or falls back to ssh there. Not for running the scheduler itself in Docker (ocs-sandbox-cluster).
license: Apache-2.0
---

# Multi-node MPI containers

The user names an image and an `mpirun` command. OCS starts the job in the
image, and the starter method of the queue puts the helpers that Open MPI
starts on the other nodes (`qrsh -inherit`) into the same image.

Tested with OCS 9.1.9 and GCS 9.1.8 (`security_mode munge,tls`), OCS 9.1.9
without MUNGE and TLS, Apptainer 1.6.1, Open MPI 4.1 and 5.0, Rocky 9 hosts, and
one Ubuntu 24.04 host among them, all on Docker nodes (lx-arm64). An earlier
version of the starter method also ran on 3 cloud VMs with systemd (lx-amd64).
Not tested: other versions, GPUs, fast networks. Say so when it matters.

## Rules

- Configuration changes on a real cluster belong to its admins: rehearse with
  `ocs-config-change` and hand over the result. Installing Apptainer on hosts
  that are not a sandbox needs the user's go-ahead.
- `qsub`, `qstat` and `qconf` calls follow `ocs-cluster-admin`: time limits, no
  editor forms.
- Jobs run as a normal user. Only the admin setup needs more rights.
- "It ran" is not proof. Check nodes and accounting (section 4).

## 1. Choose the way

| Way | When | File | Limits and accounting |
|---|---|---|---|
| Container queue | default | `assets/container_job.sh` | all nodes |
| Script with qrsh | no container queue available | `assets/mpi_qrsh.sh` | all nodes |
| Script with ssh | qrsh cannot run in the image (table in section 3) | `assets/mpi_ssh.sh` | first node only |

All three need Apptainer on the execution hosts, the image and the working
directory on shared storage, and the PE `openmpi.pe`.

## 2. Admin setup (once)

1. Apptainer on every execution host, before it accepts jobs. Rocky 9:

   ```sh
   dnf install -y epel-release
   dnf install -y https://github.com/apptainer/apptainer/releases/download/v1.6.1/apptainer-1.6.1-1.$(uname -m).rpm
   ```

   This package needs user namespaces (`sysctl user.max_user_namespaces` > 0).
2. As an OCS manager who can write to `$SGE_ROOT`, from this skill's directory:

   ```sh
   scripts/setup-container-queue.sh          # copies all.q; other source: pass its name
   ```

   It installs `container_starter.sh` and `host_env.sh` to
   `$SGE_ROOT/containerruntimes/apptainer` (must be visible on all execution
   hosts), and adds `container.q`, the PE `openmpi.pe` and the resource
   `container`. Existing queues are not changed. If the directory already has a
   starter method, it came with the release and is used as it is.

   The resource is FORCED: only jobs with `-l container` run in `container.q`.
   Never add a container queue without it. Ordinary jobs without a queue request
   would be scheduled there and fail.
3. `container.q` has its own slots next to the source queue. Unless the hosts
   have a `slots` limit (`qconf -se <host>`, `complex_values`), both queues
   together can overload a host.
4. Hosts where users build images: one ID range per user, for example
   `alice:200000:65536` in `/etc/subuid` and `/etc/subgid`. Builds work
   without it, but took far longer.

For the script ways, an ordinary queue needs the PE:
`qconf -aattr queue pe_list openmpi.pe all.q`.
`mpi_qrsh.sh` also reads `host_env.sh` from the directory above. Where nobody ran the
setup, copy `assets/host_env.sh` to shared storage and change that path in the
script.

Undo, the last two only if nothing else uses them: `qconf -dq container.q`,
`qconf -dce container`, `qconf -dp openmpi.pe`.

A `container.q` that users request with `-q container.q` comes from an earlier
version of this skill: undo it and run the script again.

## 3. Image

It needs Open MPI with Grid Engine support:

```sh
apptainer exec my.sif ompi_info | grep gridengine
```

The Ubuntu 24.04 packages have it (`assets/apps.def`: LAMMPS, GROMACS). Own
builds need `--with-sge` (`assets/openmpi4.def`, `assets/openmpi5.def`).

On a cluster with MUNGE or TLS, the starter method lends the image the libraries
of the host for them, so the image does not need its own. They need the glibc of
the host release:

| Image, on Rocky 9 hosts | qrsh in the image |
|---|---|
| Ubuntu 22.04 and 24.04, Debian 12, Rocky 9, openSUSE Leap 15.6 | works |
| Ubuntu 20.04, Rocky 8 | fails (`GLIBC_2.33 not found`): ssh way |
| Alpine 3.20 | fails (no glibc): ssh way |

## 4. Run and check

```sh
qsub -l container -pe openmpi.pe 6 -par 2 -bamount 1 -bunit C -cwd -j y \
     -v OCS_IMAGE=/shared/images/openmpi5.sif -b y mpirun my_program
```

As a script: `assets/container_job.sh`. It runs inside the image, including
its shell. For the script ways edit the two lines at the top of the file.

- `-pe openmpi.pe 6 -par 2`: 6 processes, 2 per node.
- `-bamount 1 -bunit C`: an own core per process. Without it, two Open MPI
  jobs on one node bind to the same cores.
- In `#$` lines write the full image path, `$HOME` is not expanded there.
- More directories: `export OCS_BIND=/data,/scratch`, submit with
  `-v OCS_IMAGE=<image>,OCS_BIND`. A list written into `-v` is cut at the comma.
- A shell in the image: `qrsh -pty y -l container -cwd -v OCS_IMAGE=<image> bash`.
- Never set the Open MPI launch agent in `container.q`; the starter method
  does that job.

The ssh way needs passwordless ssh between the nodes, an ssh client in the
image, and the host keys in the user's `~/.ssh/known_hosts` (ssh in the
container does not see the ssh settings of the host):

```sh
ssh-keyscan $(qconf -sel) $(qconf -sel | cut -d. -f1) >> ~/.ssh/known_hosts
```

Proof of a tight job, for 3 nodes:

- the output names all 3 hosts (`mpirun hostname`);
- `qacct -j <id>` has a record from each of the 3 hosts, the ssh way only one;
- on a host with systemd, `/proc/<pid>/cgroup` of a process shows
  `ocs.<id>...scope`, not `user.slice`.

## 5. In a sandbox

Use a 3-node sandbox (`ocs-sandbox-cluster`), install Apptainer on every node
as above and copy this skill's `assets/` and `scripts/` into the work dir's
`cluster/data`. Two things differ from real hosts:

- No systemd: after `qdel`, MPI processes stay alive. This is not a failure of
  the recipe. On hosts with systemd none were left. Do not judge `qdel` in the
  sandbox, and remove the processes afterwards.
- Building images as `gridware` needs
  `chmod u+s /usr/bin/newuidmap /usr/bin/newgidmap` on that node.

## When it fails

Read `references/troubleshooting.md`: messages, causes, fixes.
