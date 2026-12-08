#!/bin/bash
# Compare two configuration exports (export-config.sh): first the list of
# changed, added and removed objects, then the full unified diff, then a
# DIFF line and a key=value line.
#
# Usage: diff-config.sh BEFORE_DIR AFTER_DIR
# Exit 0: identical, 1: different (the expected result after a change),
# 2: usage error. Like diff(1), exit 1 is not a failure.
set -u

if [ $# -ne 2 ] || [ ! -f "$1/centry" ] || [ ! -f "$2/centry" ]; then
    echo "usage: $0 BEFORE_DIR AFTER_DIR   (directories from export-config.sh)" >&2
    exit 2
fi
before="${1%/}"
after="${2%/}"

# Directory names as literal sed patterns.
literal() {
    printf '%s' "$1" | sed 's/[][\.*^$|]/\\&/g'
}
b="$(literal "$before")"
a="$(literal "$after")"

# "Only in DIR: x" or "Only in DIR/sub: x"; DIR must be followed by / or :
# so that "snap" does not match "snap-new".
summary="$(diff -rq "$before" "$after" | sed \
    -e "s|^Files $b/\(.*\) and $a/.* differ$|changed  \1|" \
    -e "s|^Only in $b\(/[^:]*\)\{0,1\}: \(.*\)$|removed  \1/\2|" \
    -e "s|^Only in $a\(/[^:]*\)\{0,1\}: \(.*\)$|added    \1/\2|" \
    -e 's|  /|  |')"
if [ -z "$summary" ]; then
    echo "PASS  no configuration differences"
    echo "differences=0"
    exit 0
fi
count="$(echo "$summary" | wc -l | tr -d ' ')"
echo "$summary"
echo
diff -ru "$before" "$after"
echo
echo "DIFF  $count object(s) differ"
echo "differences=$count"
exit 1
