#!/bin/bash
# Make a sandbox cluster match a configuration saved with export-config.sh:
# modify or add every saved object, then DELETE objects that are not in the
# snapshot (queues, PEs, quotas, host groups, projects, users, managers...).
#
# Usage:
#   restore-config.sh --container NAME DIR
#
# Only for sandbox clusters: NAME must be a node created by cluster.sh
# (ocs-sandbox-cluster skill); any other container is refused, and there is
# no mode that runs against the cluster of the current host. The script
# copies DIR and itself into the container and runs there.
# Not restored: admin and submit hosts, exec hosts that do not exist in
# the cluster, the cell files (bootstrap, act_qmaster, ...), and jobs.
# The upstream load_config.sh cannot do this: it aborts on objects that
# already exist.
#
# Output: PASS/FAIL/INFO lines and a final key=value line. Exit 0 on
# success, 1 if an object could not be restored, 2 on usage errors.
set -u

usage() {
    echo "usage: $0 --container NAME DIR   (DIR from export-config.sh)" >&2
    exit 2
}

# Internal: the second stage runs inside the container.
if [ "${1:-}" = "--in-container" ]; then
    inside=yes
    shift
else
    inside=no
    if [ "${1:-}" != "--container" ] || [ $# -lt 2 ] || [ -z "$2" ]; then usage; fi
    container="$2"
    shift 2
fi
if [ $# -ne 1 ] || [ ! -f "$1/centry" ]; then usage; fi
src="$1"

if [ "$inside" = "no" ]; then
    # cluster.sh labels single-node sandboxes with their work dir and runs
    # the 3-node cluster as compose project ocs-sandbox-<checksum>.
    owner="$(docker container inspect -f '{{index .Config.Labels "io.hpc-gridware.ocs-sandbox.workdir"}}' "$container" 2>/dev/null)"
    project="$(docker container inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$container" 2>/dev/null)"
    case "$project" in ocs-sandbox-*) owner="${owner:-$project}" ;; esac
    if [ -z "$owner" ]; then
        echo "FAIL  $container is not a sandbox created by cluster.sh; refusing to change its configuration"
        exit 1
    fi
    tmp="$(docker exec "$container" mktemp -d)" || { echo "FAIL  cannot reach container $container"; exit 1; }
    if ! docker cp "$src/." "$container:$tmp/config" >/dev/null \
        || ! docker cp "$0" "$container:$tmp/restore-config.sh" >/dev/null; then
        echo "FAIL  docker cp into $container"
        docker exec "$container" rm -rf "$tmp"
        exit 1
    fi
    docker exec "$container" timeout 600 bash -lc "bash $tmp/restore-config.sh --in-container $tmp/config"
    rc=$?
    docker exec "$container" rm -rf "$tmp"
    [ "$rc" -eq 124 ] && echo "FAIL  restore did not finish within 600s"
    exit "$rc"
fi

command -v qconf >/dev/null 2>&1 || { echo "FAIL  no qconf (OCS environment not loaded)"; exit 1; }
src="$(cd "$src" && pwd)"
failures=0

# qconf does not always exit non-zero on errors, so its output is checked
# too. Quoted object names are removed first: a queue called "error_q" is
# not an error.
run() {
    out="$("$@" 2>&1)"
    rc=$?
    if [ $rc -ne 0 ] || echo "$out" | sed 's/"[^"]*"//g' | grep -qiE 'error|denied|unknown|not exist|rejected'; then
        echo "FAIL  $* : $(echo "$out" | head -2 | tr '\n' ' ')"
        failures=$((failures + 1))
        return 1
    fi
    return 0
}

# Objects of one type: modify existing ones, add missing ones.
# $1 dir, $2 list option, $3 modify option, $4 add option
apply_objects() {
    [ -d "$src/$1" ] || return 0
    existing="$(qconf "$2" 2>/dev/null)"
    for f in "$src/$1"/*; do
        [ -f "$f" ] || continue
        name="$(basename "$f")"
        if echo "$existing" | grep -qx "$name"; then
            run qconf "$3" "$f" || true
        else
            run qconf "$4" "$f" || true
        fi
    done
}

# Objects of one type that are not in the snapshot.
# $1 dir, $2 list option, $3 delete option
delete_extra() {
    for name in $(qconf "$2" 2>/dev/null); do
        [ -f "$src/$1/$name" ] && continue
        run qconf "$3" "$name" && echo "INFO  deleted $1/$name"
    done
}

# Make a manager or operator list match the snapshot file.
# $1 file, $2 show option, $3 add option, $4 delete option
sync_list() {
    current="$(qconf "$2" 2>/dev/null)"
    while read -r name; do
        [ -n "$name" ] || continue
        echo "$current" | grep -qx "$name" || run qconf "$3" "$name" || true
    done < "$src/$1"
    for name in $current; do
        grep -qx "$name" "$src/$1" || run qconf "$4" "$name" || true
    done
}

# Add complexes first so that queues and hosts can use them; removed
# complexes can only go once nothing references them, so -Mc runs twice.
qconf -Mc "$src/centry" >/dev/null 2>&1

apply_objects usersets -sul -Mu -Au
apply_objects projects -sprjl -Mprj -Aprj
apply_objects users -suserl -Muser -Auser
apply_objects calendars -scall -Mcal -Acal
apply_objects ckpt -sckptl -Mckpt -Ackpt
apply_objects pe -spl -Mp -Ap
# A host group can contain another one that does not exist yet: add the
# missing groups quietly once, then modify or add all of them.
if [ -d "$src/hostgroups" ]; then
    for f in "$src"/hostgroups/*; do
        [ -f "$f" ] && qconf -Ahgrp "$f" >/dev/null 2>&1
    done
fi
apply_objects hostgroups -shgrpl -Mhgrp -Ahgrp

exechosts="$(qconf -sel 2>/dev/null)"
for f in "$src"/execution/*; do
    [ -f "$f" ] || continue
    host="$(basename "$f")"
    if [ "$host" = "global" ] || echo "$exechosts" | grep -qx "$host"; then
        run qconf -Me "$f" || true
    else
        echo "INFO  skipped exec host $host (not in this cluster)"
    fi
done

apply_objects cqueues -sql -Mq -Aq
apply_objects resource_quotas -srqsl -Mrqs -Arqs

# -Mconf takes the configuration name from the file name.
if [ -d "$src/configurations" ]; then
    cd "$src/configurations" || exit 1
    for name in *; do
        if [ "$name" = "global" ] || echo "$exechosts" | grep -qx "$name"; then
            run qconf -Mconf "$name" || true
        else
            echo "INFO  skipped configuration $name (host not in this cluster)"
        fi
    done
    cd / || exit 1
fi
run qconf -Msconf "$src/schedconf" || true

if [ -s "$src/sharetree" ]; then
    run qconf -Mstree "$src/sharetree" || true
elif qconf -sstree >/dev/null 2>&1; then
    run qconf -dstree || true
fi

sync_list managers -sm -am -dm
sync_list operators -so -ao -do

delete_extra resource_quotas -srqsl -drqs
delete_extra cqueues -sql -dq
delete_extra pe -spl -dp
delete_extra ckpt -sckptl -dckpt
delete_extra calendars -scall -dcal
delete_extra hostgroups -shgrpl -dhgrp
# Users that OCS created automatically for jobs (delete_time set) are not
# in an export and stay.
for name in $(qconf -suserl 2>/dev/null); do
    [ -f "$src/users/$name" ] && continue
    qconf -suser "$name" 2>/dev/null | grep -Eq '^delete_time +[1-9]' && continue
    run qconf -duser "$name" && echo "INFO  deleted users/$name"
done
delete_extra projects -sprjl -dprj
delete_extra usersets -sul -dul

run qconf -Mc "$src/centry" || true

if [ "$failures" -eq 0 ]; then
    echo "PASS  configuration restored from snapshot"
else
    echo "FAIL  $failures object(s) not restored"
fi
echo "restore_failures=$failures"
[ "$failures" -eq 0 ]
