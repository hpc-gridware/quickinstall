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

## Layout per job: -par and -scope

OCS 9.1 lets a job override the PE's `allocation_rule` with
`-par <allocation_rule>`, for the whole job or, after `-scope master` or
`-scope slave`, for the master task or the slave tasks only (`man qsub`;
not checked on 9.0, read its `man qsub` first). One PE can then serve
several layouts. Quote `$` rules for the shell. Tested on 9.1.8 with the
`$fill_up` PE `mpi` above, 3 nodes:

| Submit | Slots granted |
|---|---|
| `-pe mpi 4` | 4 on one host (`$fill_up`) |
| `-pe mpi 3 -par 1` | 1 on each of 3 hosts |
| `-pe mpi 6 -par '$round_robin'` | 2 on each host |
| `-pe mpi 4 -par 2` (with `pe-test.sh`) | 2 hosts with 2 slots each |
| `-pe mpi 5 -scope master -par 1 -scope slave -par 2` | master task alone on one host, 2 slots on each of the two others |

The last form is for solvers whose master must run apart from the
workers; add `-q` per scope to put it into another queue (`-scope master
... -q master.q -scope slave ... -q slave.q`). The slot count must fit the
rule: `-pe mpi 4 -par 5` is rejected (`only offers 0 slots`, also with
`qsub -w v`). Check the layout with `qstat -g t` (one `MASTER` line, one
`SLAVE` line per slot) or `$PE_HOSTFILE`.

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

Solver in an Apptainer image, no MPI on the hosts: `ocs-container-mpi` skill.

## Checks

- Layout: `$PE_HOSTFILE` content matches the allocation rule.
- Exclusive: a second job with `-l exclusive=true` does not share a host:
  `qstat -s r` shows different hosts.
- Accounting: `qacct -j <id>` `granted_pe`, `slots`; tight integration
  adds per-task records when the PE has `accounting_summary FALSE`.
- Cleanup: after `qdel`, no leftover processes on the workers
  (`cluster.sh exec --node ocs-worker1 -- 'pgrep -a -u gridware'`). Exception:
  Open MPI ranks on the workers survive `qdel` in the sandbox, which has no
  systemd (seen on 9.1.9, also with `ENABLE_ADDGRP_KILL=true`). On hosts with
  systemd none were left. Remove them by hand in the sandbox.
