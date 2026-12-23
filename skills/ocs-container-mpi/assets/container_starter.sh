#!/bin/bash
# starter_method of container.q: runs every part of a job inside $OCS_IMAGE,
# the job itself and the helpers an MPI starts on the other nodes.
# Extra directories: export OCS_BIND=/data,/scratch and submit with -v OCS_BIND
[ -r "$OCS_IMAGE" ] || { echo "container.q: submit with -v OCS_IMAGE=/path/to/image.sif" >&2; exit 1; }
# binding "/" would hide the image behind the host
[ "$PWD" = / ] && { echo "container.q: do not submit from /" >&2; exit 1; }

# qrsh must work in the container: installation, MUNGE socket, libraries
L=/usr/lib64
unset SINGULARITY_BIND
export APPTAINER_BIND="$SGE_ROOT,/run/munge,$SGE_JOB_SPOOL_DIR,$PWD${OCS_BIND:+,$OCS_BIND}"
export APPTAINER_CONTAINLIBS="$L/libmunge.so.2,$L/libssl.so.3,$L/libcrypto.so.3"

# OCS/GCS 9.1.9 accepts short host names with TLS. Full names would keep
# Open MPI from recognising its own host where hostname prints the short name.
export OMPI_MCA_orte_keep_fqdn_hostnames=0 PRTE_MCA_prte_keep_fqdn_hostnames=0

# a job script lies in the local spool directory of the host
case "$1" in */job_scripts/*) APPTAINER_BIND="$APPTAINER_BIND,$(dirname "$1")" ;; esac

if [ -n "$SGE_PE_TASK_ID" ]; then
    # started with qrsh -inherit: the arguments are one shell command line
    exec apptainer -q exec "$OCS_IMAGE" /bin/sh -c "$*"
fi
exec apptainer -q exec "$OCS_IMAGE" "$@"
