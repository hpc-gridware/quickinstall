#!/bin/bash
# Single-node smoke test: build a container image from the current ocs.sh,
# install OCS in it and run a few commands and jobs. Uses its own image tag
# and container name, so it never touches other clusters or images.
#
# Usage (from the repository root):
#   smoke-test.sh X.Y.Z [containers/openSUSE/15.6|containers/Rocky/9]
# Environment:
#   EXPECT_SECURITY  expected security_mode (default: munge,tls)
#   KEEP=1           keep the container and image for inspection
set -u

version="${1:-}"
distro_dir="${2:-containers/openSUSE/15.6}"
expect_security="${EXPECT_SECURITY:-munge,tls}"
install_timeout_seconds=900

if ! echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || [ ! -f "$distro_dir/Dockerfile" ]; then
    echo "usage: $0 X.Y.Z [containers/<distro>/<release>]" >&2
    exit 2
fi

tag="$(echo "$version" | tr -d .)"
image="qi-smoke:$version"
container="qi-smoke-$tag"
failures=0

cleanup() {
    if [ "${KEEP:-0}" = "1" ]; then
        echo "KEEP=1: container $container and image $image left running"
        return
    fi
    docker rm -f "$container" >/dev/null 2>&1
    docker rmi "$image" >/dev/null 2>&1
}
trap cleanup EXIT

in_container() {
    docker exec "$container" bash -lc "$1" 2>&1
}

report() {
    if [ "$1" = "ok" ]; then
        echo "PASS  $2"
    else
        echo "FAIL  $2"
        failures=$((failures + 1))
    fi
}

echo "== building $image from $distro_dir"
docker build -q -t "$image" "$distro_dir" >/dev/null || { echo "FAIL  docker build"; exit 1; }
docker rm -f "$container" >/dev/null 2>&1
docker run -d --name "$container" --hostname "$container" -e OCS_VERSION="$version" "$image" >/dev/null \
    || { echo "FAIL  docker run"; exit 1; }

echo "== waiting for installation (up to ${install_timeout_seconds}s)"
waited=0
while :; do
    log="$(docker logs "$container" 2>&1)"
    if grep -q "installation completed successfully" <<< "$log"; then
        break
    fi
    # dnf reports a missing optional package (screen without EPEL) as
    # "Error: Unable to find a match"; ocs.sh continues, so ignore it.
    errors="$(grep -E '^ERROR|Error:|FAILED|abort' <<< "$log" | grep -v 'Unable to find a match')"
    if [ -n "$errors" ]; then
        echo "$errors" | head -5
        echo "FAIL  installation"; exit 1
    fi
    if [ "$(docker inspect -f '{{.State.Running}}' "$container")" != "true" ]; then
        echo "$log" | tail -20
        echo "FAIL  container stopped during installation"; exit 1
    fi
    if [ "$waited" -ge "$install_timeout_seconds" ]; then
        echo "FAIL  installation timed out"; exit 1
    fi
    sleep 5
    waited=$((waited + 5))
done
echo "PASS  installation completed"

version_line="$(in_container 'qstat -help | head -1')"
echo "      $version_line"
echo "$version_line" | grep -q "^OCS $version " && report ok "qstat reports OCS $version" || report fail "qstat version"

security="$(in_container 'sed -n "s/^security_mode *//p" $SGE_ROOT/$SGE_CELL/common/bootstrap')"
[ "$security" = "$expect_security" ] && report ok "security_mode $security" \
    || report fail "security_mode '$security', expected '$expect_security'"
case "$security" in
    *munge*) in_container 'pgrep munged' >/dev/null && report ok "munged running" || report fail "munged not running" ;;
esac

in_container 'qhost' | grep -q "^$container " && report ok "qhost lists $container" || report fail "qhost"
queues="$(in_container 'qstat -f')"
echo "$queues" | grep -q "^all.q@" && report ok "all.q present" || report fail "all.q missing"

qsub_out="$(in_container 'qsub -sync y -b y -o /dev/null -j y hostname')"
qsub_job="$(echo "$qsub_out" | sed -n 's/^Your job \([0-9]*\).*/\1/p')"
echo "$qsub_out" | grep -q "exited with exit code 0" && report ok "qsub job $qsub_job exit 0" || report fail "qsub: $qsub_out"

slurm_job=""
if echo "$queues" | grep -q "^slurm.q@"; then
    report ok "slurm.q present (slurm-shim)"
    slurm_job="$(in_container 'sbatch --wrap hostname -o /dev/null' | sed -n 's/^Submitted batch job \([0-9]*\).*/\1/p')"
    [ -n "$slurm_job" ] && report ok "sbatch job $slurm_job submitted" || report fail "sbatch"
else
    echo "SKIP  slurm.q missing - slurm-shim not installed (warning only in ocs.sh)"
fi

# Accounting records are flushed with a delay; right after a job qacct is empty.
sleep 20
if [ -n "$qsub_job" ]; then
    in_container "qacct -j $qsub_job" | grep -q -E '^exit_status +0' && report ok "qacct job $qsub_job exit_status 0" \
        || report fail "qacct job $qsub_job"
fi
if [ -n "$slurm_job" ]; then
    # Plain "sacct" prints an empty table in slurm-shim; query by job id.
    in_container "sacct -j $slurm_job" | grep -q "COMPLETED" && report ok "sacct job $slurm_job COMPLETED" \
        || report fail "sacct job $slurm_job"
fi

echo "== $failures failure(s)"
[ "$failures" -eq 0 ]
