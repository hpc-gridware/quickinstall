#!/bin/bash
# Rename hosts in a configuration export (export-config.sh), for example to
# load a production or an old-version export into a sandbox whose hosts
# have other names. Works on a copy: SRC stays unchanged.
#
# Usage: map-hosts.sh SRC DEST OLD=NEW [OLD=NEW ...]
# Example: map-hosts.sh prod sandbox-in node01=ocs-worker1 node02=ocs-worker2
#
# A NEW name must not be an OLD name of another mapping (no swaps or
# chains) and must not be a host of SRC already.
# Exit 0 on success, 1 on failure, 2 on usage errors.
set -u

if [ $# -lt 3 ] || [ ! -f "$1/centry" ] || [ -e "$2" ]; then
    echo "usage: $0 SRC DEST OLD=NEW [OLD=NEW ...]   (DEST must not exist)" >&2
    exit 2
fi
src="$1"; dest="$2"; shift 2

olds=" "
for pair in "$@"; do
    olds="$olds${pair%%=*} "
done
script=""
for pair in "$@"; do
    old="${pair%%=*}"; new="${pair#*=}"
    if [ "$old" = "$pair" ] || ! echo "$old" | grep -Eq '^[A-Za-z0-9._-]+$' \
        || ! echo "$new" | grep -Eq '^[A-Za-z0-9._-]+$'; then
        echo "FAIL  bad mapping '$pair', expected OLD=NEW with host names"
        exit 2
    fi
    case "$olds" in
        *" $new "*) echo "FAIL  $new is mapped and also a target; map in two steps"; exit 2 ;;
    esac
    if [ -e "$src/execution/$new" ] || [ -e "$src/configurations/$new" ]; then
        echo "FAIL  $new is already a host in $src"
        exit 1
    fi
    # Whole names only: node1 must not match node10. The names are host names,
    # so the only regex character to escape is the dot.
    old_re="$(printf '%s' "$old" | sed 's/\./\\./g')"
    script="${script}s/(^|[^A-Za-z0-9_.-])${old_re}([^A-Za-z0-9_.-]|\$)/\\1${new}\\2/g;"
done

cp -R "$src" "$dest" || exit 1
find "$dest" -type f | while read -r f; do
    # Twice, because adjacent names share the separator between them.
    sed -E -e "$script" -e "$script" "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done
for pair in "$@"; do
    old="${pair%%=*}"; new="${pair#*=}"
    for d in execution configurations; do
        [ -f "$dest/$d/$old" ] || continue
        # Several hosts can map to one sandbox host; the first one wins.
        if [ -e "$dest/$d/$new" ]; then
            rm -f "$dest/$d/$old"
            echo "INFO  $d/$old dropped: $d/$new exists already"
        else
            mv "$dest/$d/$old" "$dest/$d/$new"
        fi
    done
done
left="$(grep -rlE "$(printf '%s|' "$@" | sed -e 's/=[^|]*//g' -e 's/|$//')" "$dest" 2>/dev/null)"
[ -z "$left" ] || echo "INFO  check these files, they still contain an old name: $left"
echo "PASS  hosts mapped into $dest"
