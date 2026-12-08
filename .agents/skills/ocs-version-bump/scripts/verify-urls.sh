#!/bin/sh
# Check the download URLs ocs.sh generates for a version, without installing.
# ocs.sh runs main on load, so a copy without the trailing "main" and
# "exit 0" lines is sourced. Deleting only "exit 0" is not enough.
#
# Usage (from the repository root): verify-urls.sh X.Y.Z
set -u

version="${1:-}"
if ! echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "usage: $0 X.Y.Z" >&2
    exit 2
fi

functions_file="$(mktemp)"
trap 'rm -f "$functions_file"' EXIT
sed -e '/^main$/d' -e '/^exit 0$/d' ocs.sh > "$functions_file"

base="https://open.clusterscheduler.io/download/ocs-$version/ocs-$version"
failures=0
for pair in lx-amd64:bin-lx-amd64 lx-arm64:bin-lx-arm64 ulx-amd64:bin-ulx-amd64 common:common doc:doc; do
    arch="${pair%%:*}"
    package="${pair#*:}"
    got="$(bash -c ". '$functions_file' >/dev/null; get_download_urls '$version' '$arch'" 2>&1)"
    want="$base-$package.tar.gz"
    if [ "$got" = "$want" ]; then
        echo "OK    $arch -> $got"
    else
        echo "FAIL  $arch: got '$got', want '$want'"
        failures=$((failures + 1))
    fi
done

unknown="$(bash -c ". '$functions_file' >/dev/null; get_download_urls 99.99.99 lx-amd64" 2>&1)"
# The list contains the version; for a new default it is the last entry.
if echo "$unknown" | grep -Eq "Supported versions: (.*, )?$version(,|\$)"; then
    echo "OK    unknown version rejected, list contains $version"
else
    echo "FAIL  unknown-version message: $unknown"
    failures=$((failures + 1))
fi

[ "$failures" -eq 0 ] || exit 1
