# Bioinformatics: Nextflow, Snakemake, DRMAA

Pipelines submit many short jobs with different CPU and memory needs. What
has to work: an SMP parallel environment, memory requests, job names the
pipeline can track, and quick status queries.

## Configuration

```sh
# PE for multi-threaded tools on one host
qconf -sp make | sed -e 's/^pe_name .*/pe_name smp/' \
    -e 's/^allocation_rule .*/allocation_rule $pe_slots/' > /tmp/pe
qconf -Ap /tmp/pe
qconf -aattr queue pe_list smp all.q
```

Memory: Nextflow's `memory` directive becomes `-l virtual_free=<mem>` (see
below); `virtual_free` exists as a load value, not a consumable. For hard
limits make `h_vmem` consumable with a per-host capacity, or use
`clusterOptions`.

## Nextflow

Needs Java 17+ (install `java-21-openjdk-headless` on Rocky or
`java-21-openjdk-headless` on openSUSE) and Nextflow, pinned, on the node
that runs the head job; the work directory must be on the shared file
system (`/home/gridware` in the 3-node sandbox):

```sh
export NXF_VER=26.10.7
curl -fsSL -o nextflow \
     "https://github.com/nextflow-io/nextflow/releases/download/v$NXF_VER/nextflow"
chmod +x nextflow && ./nextflow info
```

`nextflow.config`:

```groovy
process {
    executor = 'sge'
    penv = 'smp'                    // used when cpus > 1
    clusterOptions = '-S /bin/bash'
}
executor {
    queueSize = 20
    pollInterval = '10 sec'
}
```

Nextflow's sge executor submits with `qsub`, adds `-pe <penv> <cpus>` for
`cpus > 1`, `-l h_rt` from `time`, `-l virtual_free` from `memory`, and
polls with `qstat`. nf-core pipelines have a UGE institutional profile as
a model (`nf-co.re/configs/uge`). Docs: `docs.seqera.io/nextflow/executor/sge`.

Test: `nextflow run nextflow-io/hello` from `/home/gridware`, then check
`qacct -o gridware` lists the process jobs and `.nextflow.log` has no
`Failed to submit`.

## Snakemake

Two ways:

- Generic executor (official plugin
  `snakemake-executor-plugin-cluster-generic`):
  `snakemake --executor cluster-generic --cluster-generic-submit-cmd "qsub -terse -cwd -V -pe smp {threads} -l h_rt=0:{resources.runtime}:0" --jobs 20`
  (`resources.runtime` is in minutes, a bare number in `h_rt` is seconds;
  check `snakemake --help` for the installed version's option names).
- Community SGE plugin `snakemake-executor-plugin-sge`
  (`snakemake --executor sge`), not maintained by the Snakemake project;
  evaluate before recommending it to a customer.

Install with `pip install snakemake snakemake-executor-plugin-cluster-generic`
into a virtual environment in `/home/gridware`.

## DRMAA

OCS ships DRMAA 1 only (`$SGE_ROOT/lib/<arch>/libdrmaa.so`). Python
`drmaa` and Go bindings use it. Set `DRMAA_LIBRARY_PATH` to the library.
The quickinstall repository has a DRMAA latency harness in
`containers/openSUSE/15.6/drmaa-latency/` as an example of a DRMAA client
test.

## Checks

- Jobs with `cpus > 1` got the `smp` PE: `qacct -j <id>` field
  `granted_pe smp`, `slots <n>`.
- No job failed for setup reasons: `qacct -o gridware` and per job `failed 0`.
- The pipeline reports success and its output exists in the shared dir.
