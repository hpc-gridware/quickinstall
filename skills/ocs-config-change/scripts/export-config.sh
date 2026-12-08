#!/bin/bash
# Save the configuration of an Open Cluster Scheduler cluster into DIR, one
# file per object, so that two exports can be compared with diff-config.sh
# and restored into a sandbox with restore-config.sh.
#
# Usage:
#   export-config.sh [--container NAME] DIR
#
# Without --container it runs where it is started and needs a working
# qconf (OCS environment loaded, admin host): use it on a production
# master or admin host. It is read-only for the cluster: it only runs
# "qconf -s..." through the upstream util/upgrade_modules/save_config.sh.
# With --container it copies itself into that container (a sandbox node)
# and copies the result back to DIR on this host.
#
# The result is normalized for diffing: sequence numbers, the backup date,
# automatically created users (delete_time set) and usage counters are
# removed. Files with job history or secrets that save_config.sh also copies
# (accounting, dbwriter.conf, jmx/) are removed. The export still contains
# host, user, project and path names of the site: review it before it
# leaves the site.
#
# Output: PASS/FAIL lines and a final key=value line. Exit 0 on success,
# 1 on failure, 2 on usage errors.
set -u

usage() {
    echo "usage: $0 [--container NAME] DIR   (DIR must not exist)" >&2
    exit 2
}

container=""
if [ "${1:-}" = "--container" ]; then
    if [ $# -lt 2 ] || [ -z "$2" ]; then usage; fi
    container="$2"
    shift 2
fi
if [ $# -ne 1 ] || [ -z "$1" ]; then usage; fi
dest="$1"
case "$dest" in -*) usage ;; esac
if [ -e "$dest" ]; then
    echo "FAIL  $dest exists; use a new directory"
    exit 1
fi

if [ -n "$container" ]; then
    tmp="$(docker exec "$container" mktemp -d)" || { echo "FAIL  cannot reach container $container"; exit 1; }
    if ! docker cp "$0" "$container:$tmp/export-config.sh" >/dev/null; then
        echo "FAIL  docker cp into $container"
        exit 1
    fi
    docker exec "$container" timeout 300 bash -lc "bash $tmp/export-config.sh $tmp/export" \
        | grep -v -e '^export_dir=' -e '^PASS  configuration saved'
    rc=${PIPESTATUS[0]}
    if [ "$rc" -eq 0 ]; then
        mkdir -p "$(dirname "$dest")"
        docker cp "$container:$tmp/export" "$dest" >/dev/null || { echo "FAIL  docker cp from $container"; rc=1; }
    fi
    docker exec "$container" rm -rf "$tmp"
    [ "$rc" -eq 0 ] || exit 1
    echo "PASS  configuration of $container saved to $dest"
    echo "export_dir=$dest objects=$(find "$dest" -type f | wc -l | tr -d ' ') container=$container"
    exit 0
fi

if [ -z "${SGE_ROOT:-}" ] || ! command -v qconf >/dev/null 2>&1; then
    echo "FAIL  no OCS environment (source \$SGE_ROOT/\$SGE_CELL/common/settings.sh)"
    exit 1
fi
# OCS 9.1 renamed save_sge_config.sh (9.0 and older Grid Engine).
save="$SGE_ROOT/util/upgrade_modules/save_config.sh"
[ -x "$save" ] || save="$SGE_ROOT/util/upgrade_modules/save_sge_config.sh"
[ -x "$save" ] || { echo "FAIL  no save_config.sh in $SGE_ROOT/util/upgrade_modules"; exit 1; }
log="$(mktemp)" || exit 1
if ! "$save" "$dest" >"$log" 2>&1; then
    tail -5 "$log"
    rm -f "$log"
    echo "FAIL  save_config.sh"
    exit 1
fi
rm -f "$log"
cd "$dest" || exit 1

rm -rf arseqnum jobseqnum backup_date cell/accounting* cell/dbwriter.conf cell/jmx
for f in users/*; do
    [ -f "$f" ] || continue
    if grep -Eq '^delete_time +[1-9]' "$f"; then
        rm -f "$f"
    fi
done
# Drop volatile keys including their backslash continuation lines.
for f in users/* projects/* execution/*; do
    [ -f "$f" ] || continue
    awk '
        skip && /\\$/ { next }
        skip { skip = 0; next }
        $1 ~ /^(usage|usage_time_stamp|long_term_usage|project|debited_job_usage|load_values|processors)$/ {
            if ($0 ~ /\\$/) skip = 1
            next
        }
        { print }
    ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done

# The key order of configurations differs between versions: join
# continuation lines and sort, so only values show up in a diff.
for f in configurations/*; do
    [ -f "$f" ] || continue
    awk '{ if (sub(/\\$/, "")) { line = line $0; next } print line $0; line = "" }' "$f" \
        | sort > "$f.tmp" && mv "$f.tmp" "$f"
done

echo "PASS  configuration saved to $dest"
echo "export_dir=$dest objects=$(find . -type f | wc -l | tr -d ' ')"
