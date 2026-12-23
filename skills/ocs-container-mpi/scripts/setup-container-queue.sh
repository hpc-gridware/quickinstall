#!/bin/sh
# Adds the PE openmpi.pe and the queue container.q, which runs every job inside
# the Apptainer image named in OCS_IMAGE. Run as an OCS manager who can write
# to $SGE_ROOT. Usage: setup-container-queue.sh [source_queue]  (default all.q)
set -eu

[ -n "${SGE_ROOT:-}" ] || { echo "SGE_ROOT is not set" >&2; exit 2; }
source_queue=${1:-all.q}
starter=$SGE_ROOT/site/container_starter.sh
assets=$(cd "$(dirname "$0")/../assets" && pwd)
# keep long lists on one line, so that sed can replace them
export SGE_SINGLE_LINE=1

if timeout 60 qconf -sql | grep -qx container.q; then
    echo "container.q exists already, nothing changed" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
timeout 60 qconf -sq "$source_queue" > "$work/source"

mkdir -p "$SGE_ROOT/site"
install -m 755 "$assets/container_starter.sh" "$starter"

if ! timeout 60 qconf -spl | grep -qx openmpi.pe; then
    timeout 60 qconf -Ap "$SGE_ROOT/mpi/openmpi/openmpi.pe"
fi
# for the script variants, which run in normal queues
timeout 60 qconf -aattr queue pe_list openmpi.pe "$source_queue"

sed -e 's/^qname .*/qname container.q/' \
    -e "s#^starter_method .*#starter_method $starter#" \
    -e 's/^pe_list .*/pe_list openmpi.pe/' "$work/source" > "$work/container.q"
timeout 60 qconf -Aq "$work/container.q"
