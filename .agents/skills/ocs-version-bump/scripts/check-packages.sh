#!/bin/sh
# Probe the five OCS packages of a release on open.clusterscheduler.io.
# A two-byte range request proves the file exists and is gzip without
# downloading it (the site allows 30 downloads per minute per client).
#
# Usage: check-packages.sh X.Y.Z
set -u

version="${1:-}"
if ! echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "usage: $0 X.Y.Z" >&2
    exit 2
fi

tmp_file="$(mktemp)"
trap 'rm -f "$tmp_file"' EXIT

failures=0
for package in bin-lx-amd64 bin-lx-arm64 bin-ulx-amd64 common doc; do
    url="https://open.clusterscheduler.io/download/ocs-$version/ocs-$version-$package.tar.gz"
    : > "$tmp_file"
    http_code="$(curl -s -L -m 60 -r 0-1 -o "$tmp_file" -w '%{http_code}' "$url" || echo 000)"
    magic="$(od -An -tx1 -N2 "$tmp_file" | tr -d ' \n')"
    if { [ "$http_code" = "206" ] || [ "$http_code" = "200" ]; } && [ "$magic" = "1f8b" ]; then
        echo "OK    $package ($http_code, gzip)"
    else
        echo "FAIL  $package (http $http_code, magic '$magic') $url"
        failures=$((failures + 1))
    fi
    sleep 1
done

if [ "$failures" -ne 0 ]; then
    echo "$failures package(s) missing - do not bump to $version yet." >&2
    exit 1
fi
echo "All packages for $version are live."
