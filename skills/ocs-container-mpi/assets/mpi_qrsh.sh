#!/bin/bash
#$ -N mpi_tight
#$ -cwd
#$ -j y
#$ -pe openmpi.pe 6
#$ -par 2

# ---- EDIT ----
IMAGE=${IMAGE:-$HOME/images/openmpi5.sif}
PROGRAM=${PROGRAM:-hello_mpi}
# --------------

# The list of nodes must be visible in the container
cp $PE_HOSTFILE hosts.$JOB_ID
export PE_HOSTFILE=$PWD/hosts.$JOB_ID

# Open MPI in the container starts its helpers with qrsh, in the same image
L=/usr/lib64
export APPTAINER_BIND="$SGE_ROOT,/run/munge,$PWD"
export APPTAINER_CONTAINLIBS="$L/libmunge.so.2,$L/libssl.so.3,$L/libcrypto.so.3"
export OMPI_MCA_orte_keep_fqdn_hostnames=0 PRTE_MCA_prte_keep_fqdn_hostnames=0
export OMPI_MCA_orte_launch_agent="apptainer -q exec $IMAGE orted"   # Open MPI 4
export PRTE_MCA_prte_launch_agent="apptainer -q exec $IMAGE prted"   # Open MPI 5

apptainer -q exec "$IMAGE" mpirun -np $NSLOTS $PROGRAM
rm -f hosts.$JOB_ID
