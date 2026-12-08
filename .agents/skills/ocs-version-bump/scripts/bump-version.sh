#!/bin/sh
# Bump the default OCS version in the three identical ocs.sh copies.
# Changes exactly five lines per file: the default, the stable-URL case in
# get_download_urls(), the main() validation list and both "Supported
# versions" messages. Feature thresholds ("since 9.1.7", 9.1.[0-6] globs)
# are left alone on purpose.
#
# Usage (from the repository root): bump-version.sh OLD NEW
set -eu

old="${1:-}"
new="${2:-}"
for v in "$old" "$new"; do
    if ! echo "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        echo "usage: $0 OLD NEW   (both X.Y.Z)" >&2
        exit 2
    fi
done

files="ocs.sh containers/openSUSE/15.6/ocs.sh containers/Rocky/9/ocs.sh"
expected_changes=5

for f in $files; do
    if [ ! -f "$f" ]; then
        echo "ERROR: $f not found - run from the quickinstall repository root" >&2
        exit 1
    fi
    if ! cmp -s ocs.sh "$f"; then
        echo "ERROR: $f differs from ocs.sh before the bump - sync them first" >&2
        exit 1
    fi
done

current="$(sed -n 's/^OCS_VERSION="\${OCS_VERSION:-\(.*\)}"$/\1/p' ocs.sh)"
if [ "$current" != "$old" ]; then
    echo "ERROR: current default is '$current', not '$old'" >&2
    exit 1
fi
if grep -q "\"$new\")" ocs.sh; then
    echo "ERROR: $new is already listed in ocs.sh" >&2
    exit 1
fi

old_re="$(echo "$old" | sed 's/\./\\./g')"

for f in $files; do
    sed -i.bak \
        -e "s/OCS_VERSION:-$old_re}/OCS_VERSION:-$new}/" \
        -e "s/\"$old_re\")\$/\"$old\"|\"$new\")/" \
        -e "s/\(Supported versions: .*\), $old_re\"/\1, $old, $new\"/" \
        "$f"
    changes="$(diff "$f.bak" "$f" | grep -c '^>' || true)"
    rm -f "$f.bak"
    if [ "$changes" -ne "$expected_changes" ]; then
        echo "ERROR: $f: $changes lines changed, expected $expected_changes - inspect with git diff" >&2
        exit 1
    fi
    sh -n "$f"
    bash -n "$f"
    echo "OK    $f ($changes lines)"
done

for f in $files; do
    cmp -s ocs.sh "$f" || { echo "ERROR: $f out of sync after bump" >&2; exit 1; }
done
echo "Bumped $old -> $new; all copies identical and syntax-clean."
