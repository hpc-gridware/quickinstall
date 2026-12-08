# Engineering and MPI (CAE, CFD, FEA)

Solvers like OpenFOAM, Fluent, Abaqus or LS-DYNA run as MPI jobs across
hosts, often with whole nodes and licenses per core. What has to work: a
parallel environment with the right layout, tight integration (OCS starts
and accounts the remote processes), and exclusive hosts.

## Configuration

```sh
# MPI PE: fill hosts one after the other, tight integration
qconf -sp make | sed -e 's/^pe_name .*/pe_name mpi/' \
    -e 's/^allocation_rule .*/allocation_rule $fill_up/' \
    -e 's/^control_slaves .*/control_slaves TRUE/' \
    -e 's/^job_is_first_task .*/job_is_first_task FALSE/' \
    -e 's/^accounting_summary .*/accounting_summary FALSE/' > /tmp/pe
qconf -Ap /tmp/pe
qconf -aattr queue pe_list mpi all.q

# Fixed layout: exactly 2 slots per host
qconf -sp mpi | sed -e 's/^pe_name .*/pe_name mpi2/' \
    -e 's/^allocation_rule .*/allocation_rule 2/' > /tmp/pe2
qconf -Ap /tmp/pe2
qconf -aattr queue pe_list mpi2 all.q

# Exclusive host use
qconf -sc > /tmp/c && echo "exclusive excl BOOL EXCL YES YES 0 1000" >> /tmp/c && qconf -Mc /tmp/c
for h in $(qconf -sel); do qconf -mattr exechost complex_values exclusive=true "$h"; done
```

## Workload without MPI installed

The PE layout can be tested without MPI: the job script reads
`$PE_HOSTFILE` and starts one task per granted slot with `qrsh -inherit`
(tight integration).

```sh
cat > /home/gridware/pe-test.sh <<'EOF'
#!/bin/bash
#$ -S /bin/bash
cat "$PE_HOSTFILE"
while read -r host slots _; do
    for _ in $(seq "$slots"); do qrsh -inherit "$host" hostname & done
done < "$PE_HOSTFILE"
wait
EOF
qsub -terse -V -cwd -pe mpi2 4 -o pe-test.out -j y pe-test.sh
```

`-V` passes `PATH`; the default job `PATH` has no `qrsh`.

Expected: `pe-test.out` lists two hosts with 2 slots each and four
hostnames; `qacct -j <id>` has one record for the master task and one per
`qrsh -inherit` task (because of `accounting_summary FALSE`; with `TRUE`,
the `make` default, there is a single summed record).

## With Open MPI

The images contain no MPI. On the 3-node sandbox install it on every node
(`dnf install -y openmpi openmpi-devel` on Rocky,
`zypper -n install openmpi4 openmpi4-devel` on openSUSE), then

```sh
#!/bin/bash
#$ -S /bin/bash
#$ -pe mpi 6
module load mpi/openmpi-x86_64 2>/dev/null || true
mpirun -np "$NSLOTS" hostname
```

Open MPI detects Grid Engine and starts remote ranks with `qrsh -inherit`
when built with gridengine support (`ompi_info | grep gridengine`); if not,
it falls back to ssh, which is not tight integration (no accounting, no
cleanup). Report which one ran.

## Checks

- Layout: `$PE_HOSTFILE` content matches the allocation rule.
- Exclusive: a second job with `-l exclusive=true` does not share a host:
  `qstat -s r` shows different hosts.
- Accounting: `qacct -j <id>` `granted_pe`, `slots`; tight integration
  adds per-task records when the PE has `accounting_summary FALSE`.
- Cleanup: after `qdel`, no leftover processes on the workers
  (`cluster.sh exec --node ocs-worker1 -- 'pgrep -a -u gridware'`).
