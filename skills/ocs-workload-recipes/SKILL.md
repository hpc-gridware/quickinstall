---
name: ocs-workload-recipes
description: Realistic test workloads for Open Cluster Scheduler (OCS, formerly known as Sun Grid Engine / SGE) and Gridware Cluster Scheduler clusters, to prove that a configuration works for a domain - EDA regressions with license consumables and quotas, bioinformatics pipelines (Nextflow sge executor, Snakemake, DRMAA), MPI and engineering (CAE) parallel jobs, generic HPC arrays and dependencies, and AI agents running as jobs or submitting jobs. Use this whenever the user wants to test or demonstrate a Grid Engine cluster or a config change with workloads like theirs, run Nextflow or Snakemake on Grid Engine, set up a cluster for agents, or asks what a domain needs from the scheduler configuration.
license: Apache-2.0
---

# Workload recipes

Rules that always apply:

- Run recipes in a sandbox (`ocs-sandbox-cluster` skill). Installing
  software from the internet inside the sandbox is fine; never inside a
  customer cluster without asking.
- Configuration commands follow `ocs-cluster-admin` (no editor forms, time
  limits); snapshot first with `ocs-config-change` so it can be rolled
  back.

Each reference file lists, for one domain: the cluster configuration the
workload needs, submit commands, the expected result and how to check it.

| Domain | File | Typical checks |
|---|---|---|
| EDA (chip design verification, simulation regressions) | `references/eda.md` | License consumables, per-user and per-project quotas, large arrays, priorities |
| Bioinformatics (Nextflow, Snakemake, DRMAA) | `references/bioinformatics.md` | Executor configuration, memory and PE mapping, many short jobs |
| Engineering / MPI (CAE, CFD, FEA) | `references/engineering-mpi.md` | PE layout across hosts, per-job layout (`-par`, `-scope`), tight integration, exclusive hosts |
| Generic HPC | `references/hpc-generic.md` | Arrays, dependencies, runtime and memory limits, GPUs |
| AI agents in and on the cluster | `references/agents-in-cluster.md` | Agent as a job, agents submitting jobs, quotas, least privilege |

MPI jobs from Apptainer or Singularity images: `ocs-container-mpi` skill.

## How to use a recipe

1. Pick the domain, read its file.
2. Apply the required configuration in the sandbox; with the
   `ocs-config-change` skill snapshot before, so it can be rolled back.
3. Submit the workload from the 3-node cluster as `gridware`, with scripts
   in `/home/gridware` (shared by all nodes; the work dir's `cluster/data` on
   the host). Single node: as root, files via `docker cp`.
4. Check the expected result with the check commands. Compare the expected
   and actual outcome in the report; a recipe that "ran" is not yet a pass.
5. Clean up: `qdel` remaining jobs, restore the snapshot.

The images contain no MPI, Nextflow, Snakemake, Java or Python packages
beyond the base OS; each recipe says what to install and how.

Keep test jobs short (`sleep 5` to `sleep 60`) and small (tens of tasks)
unless the user asks for scale tests; the sandbox runs on one machine.
