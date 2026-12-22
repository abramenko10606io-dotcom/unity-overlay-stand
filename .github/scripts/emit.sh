#!/usr/bin/env bash
# Publish a file as base64 check-run annotations (GitHub caps each at 4 KB and
# 10 per step). Usage: emit.sh <file> <name> <page>
set -euo pipefail
base64 -w0 "$1" > /tmp/emit.b64
total=$(( ($(stat -c%s /tmp/emit.b64) + 3999) / 4000 ))
for i in $(seq $(( $3 * 10 )) $(( $3 * 10 + 9 ))); do
  [ "$i" -lt "$total" ] || break
  echo "::notice title=$2.$i.$total::$(dd if=/tmp/emit.b64 bs=4000 skip="$i" count=1 status=none)"
done
