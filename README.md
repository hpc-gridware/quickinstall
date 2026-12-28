# quickinstall

Scripts for a simple and automatic installation of Open Cluster Scheduler
(OCS, formerly known as Sun Grid Engine) in VMs or containers, plus agent
skills that let AI coding agents build and drive disposable OCS test
clusters (see "Using with AI agents").

## Example

Quick install of Open Cluster Scheduler on one node with qmaster and execution
daemon. Without setting OCS_VERSION it installs the latest release (like 9.0.9).

```bash
curl -s https://raw.githubusercontent.com/hpc-gridware/quickinstall/refs/heads/main/ocs.sh | OCS_VERSION=9.0.8 sh  
```

The installation of the OCS can be adapted by modifying the installation
template within the script and subsequently executing the script locally.

## Options

Environment variables of `ocs.sh`:

| Variable | Default | Effect |
|---|---|---|
| `OCS_VERSION` | latest supported | OCS release to install |
| `OCS_PACKAGE_DIR` | unset | use pre-downloaded packages from this directory |
| `OCS_DOWNLOAD_SOURCE` | unset | `clusterscheduler` downloads every version from open.clusterscheduler.io |
| `OCS_MUNGE` | `true` since 9.1.7, else `false` | installs munged and OCS with MUNGE authentication (9.1.0 and later) |
| `OCS_TLS` | `true` since 9.1.7, else `false` | installs OpenSSL 3 and OCS with TLS encryption (9.1.7 and later, not on ulx-amd64) |
| `OCS_SLURM_SHIM` | `false` | `true` also installs [slurm-shim](https://github.com/hpc-gridware/slurm-shim) (`sbatch`, `srun`, ...) |
| `SLURM_SHIM_VERSION` | `latest` | slurm-shim release to install, e.g. `v0.9.1` |

```bash
curl -s https://raw.githubusercontent.com/hpc-gridware/quickinstall/refs/heads/main/ocs.sh | OCS_SLURM_SHIM=true sh
```

From 9.1.7 on, OCS is installed with `inst_sge -munge -tls` by default. On a
multi-host cluster every host then needs munged with the same key
(`/etc/munge/munge.key`) and OpenSSL 3; TLS certificates are created and
renewed by OCS itself. `OCS_MUNGE=false OCS_TLS=false` installs without both.

The container images in `containers/` also enable `OCS_MUNGE` for 9.1.x and
`OCS_SLURM_SHIM` by default.

## Multi-Node

The subdirectory contains a multi-node container installation using docker compose
for (integration) testing.

```bash
docker-compose up -d

# wait until system is installed
docker-compose logs -f

# login to the container
docker exec -it ocs-master bash
```

Inside the container, source the settings and check the cluster:

```console
ocs-master:/ # source /opt/ocs/default/common/settings.sh
ocs-master:/ # qhost
HOSTNAME                ARCH         NCPU  NSOC  NCOR  NTHR   LOAD  MEMTOT  MEMUSE  SWAPTO  SWAPUS
--------------------------------------------------------------------------------------------------
global                  -               -     -     -     -      -       -       -       -       -
ocs-master              lx-arm64       14     1    14    14   2.17    7.7G    3.2G 1024.0M     0.0
ocs-worker1             lx-arm64       14     1    14    14   2.18    7.7G    3.2G 1024.0M     0.0
ocs-worker2             lx-arm64       14     1    14    14   2.18    7.7G    3.2G 1024.0M     0.0
ocs-master:/ #
```

## Using with AI agents

This repository is also a Claude Code plugin, `open-cluster-scheduler-sandbox`:
agent skills to create disposable Open Cluster Scheduler (formerly known as
Sun Grid Engine) and Gridware Cluster Scheduler clusters in Docker, configure
queues, parallel environments, consumables and resource quotas with `qconf`,
rehearse configuration changes and upgrades with snapshots, diffs and
rollback, and run EDA, bioinformatics (Nextflow, Snakemake), MPI and agent
workloads on them.

In Claude Code:

```
/plugin marketplace add hpc-gridware/quickinstall
/plugin install open-cluster-scheduler-sandbox@open-cluster-scheduler-sandbox
```

Then ask for example "start a 3-node OCS 9.1.8 sandbox and show that jobs
run on every node" or "rehearse raising all.q to 4 slots and write a change
report with rollback".

| Skill | Use |
|---|---|
| `ocs-sandbox-cluster` | Create, check, use, reset and remove sandbox clusters (`scripts/cluster.sh`) |
| `ocs-cluster-admin` | Non-interactive `qconf`, job submission, Slurm/PBS/LSF to OCS mapping |
| `ocs-config-change` | Snapshot, change, test, diff, roll back, change report; read-only production export |
| `ocs-upgrade-rehearsal` | Old and new version side by side, carry configuration over, compare |
| `ocs-workload-recipes` | EDA, bioinformatics, MPI, generic HPC and AI agent test workloads |
| `ocs-container-mpi` | Multi-node MPI and GPU jobs from Apptainer images: container queue, job scripts, PyTorch, Open MPI 4 and 5 image recipes |

Two Claude Code subagents come with it: `ocs-sandbox-operator` (runs the
sandbox and reports briefly) and `ocs-change-reviewer` (read-only review of
change reports).

### Codex (ChatGPT) and other agents

Codex, Copilot, Gemini CLI and Cursor read the same skills in Agent
Skills format. The skills need Docker and a shell on your machine, so they
work in local agents such as the Codex CLI, IDE extension or desktop app,
not in the ChatGPT web chat. Link them into your personal skills directory:

```sh
git clone https://github.com/hpc-gridware/quickinstall ~/quickinstall
mkdir -p ~/.agents/skills
for s in ~/quickinstall/skills/ocs-*; do ln -s "$s" ~/.agents/skills/; done
```

Restart the agent and ask, for example, "start a single node OCS sandbox
and run the smoke test". Update with `git -C ~/quickinstall pull`. For one
project only, link them into that project's `.agents/skills/` instead.

The scripts find the `containers/` directory of the checkout through the
links. If you copy the skills instead, or use a skills installer such as
`npx skills add hpc-gridware/quickinstall`, set `QUICKINSTALL_DIR` to a
checkout. Pick the skills from `skills/`; `.agents/skills/ocs-version-bump`
is for maintainers of this repository.

The sandboxes need Docker and act only on containers they created. Clusters
are created in `./.ocs-sandbox/` of the current project.
