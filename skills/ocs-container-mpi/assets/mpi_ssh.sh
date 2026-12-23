#!/bin/bash
#$ -N mpi_ssh
#$ -cwd
#$ -j y
#$ -pe openmpi.pe 6
#$ -par 2

# ---- EDIT ----
IMAGE=${IMAGE:-$HOME/images/openmpi5.sif}
PROGRAM=${PROGRAM:-hello_mpi}
# --------------

awk '{n[$1] += $2} END {for (h in n) print h " slots=" n[h]}' "$PE_HOSTFILE" > $TMPDIR/hosts
unset PE_HOSTFILE                       # Open MPI then uses ssh, not qrsh

export APPTAINER_BIND="$PWD"
export OMPI_MCA_orte_keep_fqdn_hostnames=0 PRTE_MCA_prte_keep_fqdn_hostnames=0
export OMPI_MCA_orte_launch_agent="apptainer -q exec $IMAGE orted"   # Open MPI 4
export PRTE_MCA_prte_launch_agent="apptainer -q exec $IMAGE prted"   # Open MPI 5

apptainer -q exec --bind $TMPDIR "$IMAGE" mpirun -np $NSLOTS --hostfile $TMPDIR/hosts $PROGRAM
