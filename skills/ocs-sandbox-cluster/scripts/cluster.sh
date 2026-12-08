#!/bin/bash
# Create, check, use and remove a disposable Open Cluster Scheduler (OCS)
# sandbox cluster built from the quickinstall containers.
#
# Usage:
#   cluster.sh [--workdir DIR] COMMAND ...
#   cluster.sh up [--nodes 1|3] [--distro rocky|opensuse] [--version X.Y.Z]
#                 [--package-dir DIR] [--name NAME]
#   cluster.sh wait
#   cluster.sh status
#   cluster.sh exec [--node NAME] [--user USER] [--timeout S] -- CMD...
#   cluster.sh smoke
#   cluster.sh down [--wipe]
#
# The work dir defaults to ./.ocs-sandbox (or OCS_SANDBOX_DIR). It holds a
# copy of the distro directory, the job data dir and the state file; the
# repository is never modified. "up" without options starts the sandbox of
# the work dir again with the options it was created with.
# OCS_MUNGE, OCS_TLS, OCS_SLURM_SHIM and SLURM_SHIM_VERSION are passed to the
# first start like in the quickinstall README.
#
# "up" and "wait" take up to 20 minutes, "smoke" a few minutes. If a caller
# stops "up" early, "wait" continues waiting for the same sandbox.
#
# Output: PASS/FAIL/INFO lines on stdout, and for up/wait/status/smoke a final
# line of key=value pairs. Exit 0 on success, 1 on failure, 2 on usage
# errors; "exec" returns the exit code of the command (124: time limit hit).
set -u

# -P: the skill may be installed as a symlink (for example ~/.agents/skills).
script_dir="$(cd "$(dirname "$0")" && pwd -P)"
repo_dir="${QUICKINSTALL_DIR:-$(cd "$script_dir/../../.." && pwd)}"
workdir="${OCS_SANDBOX_DIR:-./.ocs-sandbox}"
owner_label="io.hpc-gridware.ocs-sandbox.workdir"
compose_nodes="ocs-master ocs-worker1 ocs-worker2"
wait_seconds=1200

usage() {
    sed -n '/^# Usage:/,/^#$/p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
}

pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; exit 1; }
info() { echo "INFO  $*"; }

# Every option takes a value. Without this check "shift 2" fails on a missing
# value and the option loop never ends.
need_value() {
    if [ $# -lt 2 ] || [ -z "$2" ]; then usage; fi
}

# Resolve the work dir to an absolute path; it is compared with docker labels.
# The compose project name is derived from it, so every work dir has its own
# volumes (installation, MUNGE key) and one work dir cannot reuse or delete
# the volumes of another.
absolute_workdir() {
    mkdir -p "$workdir" || fail "cannot create work dir $workdir"
    workdir="$(cd "$workdir" && pwd)"
    marker="$workdir/.ocs-sandbox-cluster"
    project="ocs-sandbox-$(printf '%s' "$workdir" | cksum | cut -d' ' -f1)"
}

# Returns 1 if a value is invalid. The values end up in docker arguments,
# container names and the compose override file.
validate_options() {
    case "$NODES" in 1|3) ;; *) return 1 ;; esac
    case "$DISTRO" in rocky|opensuse) ;; *) return 1 ;; esac
    echo "$NAME" | grep -Eq '^[a-z][a-z0-9-]*$' || return 1
    [ -z "$VERSION" ] || echo "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || return 1
    [ -z "$PACKAGE_DIR" ] || echo "$PACKAGE_DIR" | grep -Eq '^/[A-Za-z0-9._/ +@-]*$' || return 1
}

# The state file is parsed, never sourced: a work dir from an untrusted
# checkout must not run code on the host.
read_state() {
    NODES=""; DISTRO=""; VERSION=""; PACKAGE_DIR=""; NAME=""
    while IFS='=' read -r key value; do
        case "$key" in
            NODES) NODES="$value" ;;
            DISTRO) DISTRO="$value" ;;
            VERSION) VERSION="$value" ;;
            PACKAGE_DIR) PACKAGE_DIR="$value" ;;
            NAME) NAME="$value" ;;
        esac
    done < "$workdir/cluster.env"
    NAME="${NAME:-ocs-sandbox}"
    validate_options || fail "invalid state file $workdir/cluster.env"
}

load_state() {
    absolute_workdir
    [ -f "$workdir/cluster.env" ] || fail "no sandbox in $workdir (run: cluster.sh up)"
    read_state
}

save_state() {
    printf 'NODES=%s\nDISTRO=%s\nVERSION=%s\nPACKAGE_DIR=%s\nNAME=%s\n' \
        "$NODES" "$DISTRO" "$VERSION" "$PACKAGE_DIR" "$NAME" > "$workdir/cluster.env"
}

compose() {
    docker compose -p "$project" --project-directory "$workdir/cluster" "$@"
}

master_node() {
    if [ "$NODES" = "1" ]; then echo "$NAME"; else echo "ocs-master"; fi
}

node_list() {
    if [ "$NODES" = "1" ]; then echo "$NAME"; else echo "$compose_nodes"; fi
}

# Run a command in a node with the OCS environment and a time limit. OCS
# clients retry forever when munged or the qmaster is down.
node_run() {
    local target="$1" seconds="$2"
    shift 2
    docker exec "$target" timeout "$seconds" bash -lc "$*" 2>&1
}

ocs_version() {
    node_run "$1" 30 'qstat -help | head -1' | awk '{print $2}'
}

# Owner of a container: the work dir this script created it from, or the
# compose working dir for containers from any other compose project.
container_owner() {
    owner="$(docker container inspect -f "{{index .Config.Labels \"$owner_label\"}}" "$1" 2>/dev/null)"
    if [ -z "$owner" ]; then
        owner="$(docker container inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$1" 2>/dev/null)"
    fi
    echo "$owner"
}

expected_owner() {
    if [ "$NODES" = "1" ]; then echo "$workdir"; else echo "$workdir/cluster"; fi
}

# Refuse to act if a container with one of our names belongs to someone else.
# Helpers use local loop variables: callers keep their own $node.
check_ownership() {
    local n owner
    for n in $(node_list); do
        docker container inspect "$n" >/dev/null 2>&1 || continue
        owner="$(container_owner "$n")"
        if [ "$owner" != "$(expected_owner)" ]; then
            fail "container $n belongs to '${owner:-unknown}', not to this sandbox ($workdir); stop and ask its owner"
        fi
    done
}

# The compose cluster uses the fixed subnet 10.100.0.0/16. Any other docker
# network in that range (other quickinstall checkouts, qontrol demo, VPNs)
# makes "docker compose up" fail or misroute.
check_subnet() {
    for net in $(docker network ls --format '{{.Name}}'); do
        [ "$net" = "${project}_ocs-cluster" ] && continue
        subnets="$(docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' "$net" 2>/dev/null)"
        case "$subnets" in
            *10.100.*) fail "docker network $net already uses 10.100.0.0/16 ($subnets); only one compose cluster per host" ;;
        esac
    done
}

distro_dir() {
    case "$1" in
        rocky) echo "$repo_dir/containers/Rocky/9" ;;
        opensuse) echo "$repo_dir/containers/openSUSE/15.6" ;;
    esac
}

# Copy the distro directory without its job data and extras into the work dir.
copy_distro() {
    [ -d "$repo_dir/containers" ] \
        || fail "no quickinstall checkout at $repo_dir; set QUICKINSTALL_DIR to a checkout of github.com/hpc-gridware/quickinstall"
    src="$(distro_dir "$DISTRO")"
    mkdir -p "$workdir/cluster/data"
    (cd "$src" && tar cf - --exclude ./data --exclude ./drmaa-latency .) | (cd "$workdir/cluster" && tar xf -) \
        || fail "cannot copy $src to $workdir/cluster"
}

# Pre-downloaded OCS or GCS packages (ocs-X.Y.Z-* or gcs-X.Y.Z-* tarballs).
# The compose file has no OCS_PACKAGE_DIR, so an override file adds it.
write_package_override() {
    override="$workdir/cluster/docker-compose.override.yml"
    rm -f "$override"
    [ -n "$PACKAGE_DIR" ] || return 0
    cat > "$override" <<EOF
services:
  ocs-master:
    volumes:
      - "$PACKAGE_DIR:/packages:ro"
    environment:
      - OCS_PACKAGE_DIR=/packages
EOF
}

# The work dir may be a directory with other content. cluster/ is only
# created, refreshed and deleted when the marker file says it is ours. It is
# copied again when the state file is gone (after a partial wipe).
prepare_cluster_dir() {
    if [ -d "$workdir/cluster" ] && [ ! -f "$marker" ]; then
        fail "$workdir/cluster exists and was not created by cluster.sh; use another --workdir"
    fi
    if [ ! -f "$workdir/cluster/Dockerfile" ] || [ ! -f "$workdir/cluster.env" ]; then
        touch "$marker"
        copy_distro
        write_package_override
    fi
}

start_single() {
    image="ocs-sandbox-$DISTRO"
    if docker container inspect "$NAME" >/dev/null 2>&1; then
        docker start "$NAME" >/dev/null || fail "docker start $NAME"
        pass "restarted existing $NAME (installation kept)"
        return
    fi
    info "building image $image"
    docker build -q -t "$image" "$workdir/cluster" >/dev/null || fail "docker build $image"
    args=(-d --name "$NAME" --hostname "$NAME" --label "$owner_label=$workdir")
    if [ -n "$VERSION" ]; then
        args+=(-e "OCS_VERSION=$VERSION")
    fi
    for var in OCS_MUNGE OCS_TLS OCS_SLURM_SHIM SLURM_SHIM_VERSION; do
        if [ -n "${!var:-}" ]; then
            args+=(-e "$var=${!var}")
        fi
    done
    if [ -n "$PACKAGE_DIR" ]; then
        args+=(-v "$PACKAGE_DIR:/packages:ro" -e OCS_PACKAGE_DIR=/packages)
    fi
    docker run "${args[@]}" "$image" >/dev/null || fail "docker run $NAME"
    pass "started $NAME ($DISTRO)"
}

start_compose() {
    check_subnet
    info "building and starting $compose_nodes"
    OCS_VERSION="$VERSION" compose up -d --build >"$workdir/compose-up.log" 2>&1 \
        || { tail -20 "$workdir/compose-up.log"; fail "docker compose up (log: $workdir/compose-up.log)"; }
    pass "started $compose_nodes ($DISTRO)"
}

# Options not given are taken from the existing sandbox; options given must
# match it.
cmd_up() {
    opt_nodes=""; opt_distro=""; opt_version="${OCS_VERSION:-}"; opt_package_dir=""; opt_name=""
    while [ $# -gt 0 ]; do
        need_value "$@"
        case "$1" in
            --nodes) opt_nodes="$2" ;;
            --distro) opt_distro="$2" ;;
            --version) opt_version="$2" ;;
            --package-dir) opt_package_dir="$2" ;;
            --name) opt_name="$2" ;;
            *) usage ;;
        esac
        shift 2
    done
    if [ -n "$opt_package_dir" ]; then
        [ -d "$opt_package_dir" ] || fail "package dir $opt_package_dir not found"
        opt_package_dir="$(cd "$opt_package_dir" && pwd)"
    fi
    absolute_workdir
    if [ -f "$workdir/cluster.env" ]; then
        read_state
        original="--nodes $NODES --distro $DISTRO${VERSION:+ --version $VERSION}${PACKAGE_DIR:+ --package-dir $PACKAGE_DIR}"
        [ "$NODES" = "3" ] || original="$original --name $NAME"
        mismatch=no
        [ -z "$opt_nodes" ] || [ "$opt_nodes" = "$NODES" ] || mismatch=yes
        [ -z "$opt_distro" ] || [ "$opt_distro" = "$DISTRO" ] || mismatch=yes
        [ -z "$opt_version" ] || [ "$opt_version" = "$VERSION" ] || mismatch=yes
        [ -z "$opt_package_dir" ] || [ "$opt_package_dir" = "$PACKAGE_DIR" ] || mismatch=yes
        [ -z "$opt_name" ] || [ "$opt_name" = "$NAME" ] || mismatch=yes
        if [ "$mismatch" = "yes" ]; then
            fail "$workdir holds a sandbox created with 'up $original'; run 'cluster.sh up' without options to start it, use another --workdir for a second sandbox, or replace it (deletes its installation and job history) with 'cluster.sh down --wipe'"
        fi
    else
        NODES="${opt_nodes:-1}"; DISTRO="${opt_distro:-rocky}"
        VERSION="$opt_version"; PACKAGE_DIR="$opt_package_dir"
        # Single-node sandboxes can run side by side under different names;
        # the 3-node cluster has fixed names.
        if [ "$NODES" = "3" ]; then
            [ -z "$opt_name" ] || usage
            NAME="ocs-master"
        else
            NAME="${opt_name:-ocs-sandbox}"
        fi
        validate_options || usage
    fi
    check_ownership
    prepare_cluster_dir
    save_state
    if [ "$NODES" = "1" ]; then
        start_single
    else
        start_compose
    fi
    cmd_wait
}

# Fail early when a node stopped or its installation failed. Only log lines
# of the current container start count.
check_nodes() {
    local n since
    for n in $(node_list); do
        if [ "$(docker container inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != "true" ]; then
            docker logs --tail 20 "$n" 2>&1
            fail "container $n is not running"
        fi
        since="$(docker container inspect -f '{{.State.StartedAt}}' "$n")"
        if docker logs --since "$since" "$n" 2>&1 | grep -E '^ERROR|installation failed' | grep -qv 'Unable to find a match'; then
            docker logs --since "$since" --tail 20 "$n" 2>&1
            fail "installation failed in $n (full log: docker logs $n)"
        fi
    done
}

# Ready means: one all.q instance per node and a probe job that finishes.
# qhost alone only shows that an execd has contacted the qmaster.
cmd_wait() {
    [ $# -eq 0 ] || usage
    [ -n "${NODES:-}" ] || load_state
    master="$(master_node)"
    waited=0
    info "waiting for $NODES all.q instance(s) (up to ${wait_seconds}s)"
    while :; do
        check_nodes
        instances="$(node_run "$master" 30 'qstat -f' | grep -c '^all\.q@')"
        [ "$instances" -ge "$NODES" ] && break
        if [ "$waited" -ge "$wait_seconds" ]; then
            fail "only $instances of $NODES all.q instance(s) after ${wait_seconds}s (docker logs $master)"
        fi
        sleep 10
        waited=$((waited + 10))
    done
    pass "$instances all.q instance(s)"
    # -sync y works in all versions (9.1 prefers -sync x).
    probe="$(node_run "$master" 180 'qsub -sync y -b y -o /dev/null -j y true')"
    if ! echo "$probe" | grep -q 'exited with exit code 0'; then
        echo "$probe" | tail -5
        fail "probe job did not finish; if jobs stay in qw run: cluster.sh exec -- 'qconf -kt scheduler; qconf -at scheduler'"
    fi
    pass "probe job finished"
    echo "ready=yes nodes=$NODES instances=$instances version=$(ocs_version "$master") master=$master workdir=$workdir"
}

cmd_status() {
    [ $# -eq 0 ] || usage
    load_state
    master="$(master_node)"
    running=0
    for node in $(node_list); do
        if [ "$(docker container inspect -f '{{.State.Running}}' "$node" 2>/dev/null)" = "true" ]; then
            running=$((running + 1))
        else
            echo "FAIL  $node not running"
        fi
    done
    # shellcheck disable=SC2016
    security="$(node_run "$master" 30 'sed -n "s/^security_mode *//p" $SGE_ROOT/$SGE_CELL/common/bootstrap')"
    hosts="$(node_run "$master" 30 'qhost' | grep -vcE '^(HOSTNAME|-|global)')"
    instances="$(node_run "$master" 30 'qstat -f' | grep -c '^all\.q@')"
    jobs="$(node_run "$master" 30 "qstat -u '*'" | grep -cE '^ *[0-9]+ ')"
    echo "nodes=$NODES running=$running distro=$DISTRO version=$(ocs_version "$master") security=${security:-none} exec_hosts=$hosts all_q_instances=$instances jobs=$jobs master=$master workdir=$workdir"
    [ "$running" -eq "$NODES" ]
}

cmd_exec() {
    load_state
    node="$(master_node)"; user=""; seconds=300
    while [ $# -gt 0 ]; do
        [ "$1" = "--" ] && { shift; break; }
        need_value "$@"
        case "$1" in
            --node) node="$2" ;;
            --user) user="$2" ;;
            --timeout) seconds="$2" ;;
            *) usage ;;
        esac
        shift 2
    done
    [ $# -gt 0 ] || usage
    case "$seconds" in *[!0-9]*) usage ;; esac
    case " $(node_list) " in
        *" $node "*) ;;
        *) fail "node $node is not part of this sandbox (nodes: $(node_list))" ;;
    esac
    check_ownership
    if [ -n "$user" ]; then
        docker exec -u "$user" "$node" timeout "$seconds" bash -lc "$*"
    else
        docker exec "$node" timeout "$seconds" bash -lc "$*"
    fi
}

# A job on every node, an array job, sbatch when slurm-shim is installed and
# the accounting record of the first job.
cmd_smoke() {
    [ $# -eq 0 ] || usage
    load_state
    master="$(master_node)"
    failures=0
    first_job=""
    for node in $(node_list); do
        out="$(node_run "$master" 180 "qsub -sync y -b y -o /dev/null -j y -l h=$node hostname")"
        job="$(echo "$out" | sed -n 's/^Your job \([0-9]*\).*/\1/p')"
        if echo "$out" | grep -q 'exited with exit code 0'; then
            pass "job $job on $node"
            [ -n "$first_job" ] || first_job="$job"
        else
            echo "FAIL  job on $node: $(echo "$out" | tail -1)"; failures=$((failures + 1))
        fi
    done
    out="$(node_run "$master" 300 'qsub -sync y -t 1-6 -b y -o /dev/null -j y hostname')"
    if [ "$(echo "$out" | grep -c 'exited with exit code 0')" -eq 6 ]; then
        pass "array job with 6 tasks"
    else
        echo "FAIL  array job: $(echo "$out" | tail -1)"; failures=$((failures + 1))
    fi
    if node_run "$master" 30 'qstat -f' | grep -q '^slurm\.q@'; then
        out="$(node_run "$master" 60 'sbatch --wrap hostname -o /dev/null')"
        if echo "$out" | grep -q '^Submitted batch job'; then
            pass "sbatch ($out)"
        else
            echo "FAIL  sbatch: $out"; failures=$((failures + 1))
        fi
    else
        info "no slurm.q, sbatch skipped"
    fi
    # The accounting record appears within about 20 seconds.
    accounted=no
    if [ -n "$first_job" ]; then
        for _ in 1 2 3 4 5 6; do
            if node_run "$master" 30 "qacct -j $first_job" | grep -qE '^exit_status +0'; then
                accounted=yes; break
            fi
            sleep 10
        done
    fi
    if [ "$accounted" = "yes" ]; then
        pass "qacct record of job $first_job"
    else
        echo "FAIL  no qacct record of job ${first_job:-(no job finished)} after 60s"; failures=$((failures + 1))
    fi
    echo "smoke_failures=$failures nodes=$NODES"
    [ "$failures" -eq 0 ]
}

cmd_down() {
    wipe=no
    case "${1:-}" in
        "") ;;
        --wipe) wipe=yes; shift ;;
        *) usage ;;
    esac
    [ $# -eq 0 ] || usage
    load_state
    check_ownership
    if [ "$NODES" = "1" ]; then
        if [ "$wipe" = "yes" ]; then
            docker rm -f "$NAME" >/dev/null 2>&1
            # Fails while another single-node sandbox uses the image.
            docker rmi "ocs-sandbox-$DISTRO" >/dev/null 2>&1
        else
            docker stop "$NAME" >/dev/null 2>&1
        fi
    else
        if [ "$wipe" = "yes" ]; then
            compose down -v --rmi local >/dev/null 2>&1 || fail "docker compose down -v"
        else
            compose down >/dev/null 2>&1 || fail "docker compose down"
        fi
    fi
    if [ "$wipe" = "no" ]; then
        pass "sandbox stopped, installation kept (cluster.sh up starts it again)"
        return
    fi
    rm -f "$workdir/cluster.env" "$workdir/compose-up.log"
    if [ -f "$marker" ]; then
        rm -rf "$workdir/cluster"
        if [ -d "$workdir/cluster" ]; then
            info "kept $workdir/cluster: files written by container users remain; remove them with sudo rm -rf"
        else
            rm -f "$marker"
        fi
    elif [ -d "$workdir/cluster" ]; then
        info "kept $workdir/cluster: not created by cluster.sh"
    fi
    if rmdir "$workdir" 2>/dev/null; then
        pass "sandbox removed (containers, volumes, images, $workdir)"
    else
        pass "sandbox removed (containers, volumes, images); kept $workdir (it holds other files)"
    fi
}

if [ "${1:-}" = "--workdir" ]; then
    need_value "$@"
    workdir="$2"
    shift 2
fi
command="${1:-}"
[ $# -gt 0 ] && shift

command -v docker >/dev/null 2>&1 || fail "docker not found"
case "$command" in
    up) cmd_up "$@" ;;
    wait) cmd_wait "$@" ;;
    status) cmd_status "$@" ;;
    exec) cmd_exec "$@" ;;
    smoke) cmd_smoke "$@" ;;
    down) cmd_down "$@" ;;
    *) usage ;;
esac
