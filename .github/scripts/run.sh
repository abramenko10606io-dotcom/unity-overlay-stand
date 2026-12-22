#!/usr/bin/env bash
# Runs a command; on failure publishes the end of its log as error annotations,
# which are readable through the GitHub API.
# Usage: run.sh <title> <command...>
title=$1; shift
log=$(mktemp)
"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ]; then
  python3 - "$title" "$log" <<'PY'
import re, sys
title, path = sys.argv[1], sys.argv[2]
def emit(name, body):
    body = body.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
    print(f"::error title={name}::{body}")


full = re.sub(r"\x1b\[[0-9;]*m", "", open(path, errors="replace").read())
lines = full.split("\n")
heads = [
    "\n".join(lines[i : i + 22])
    for i, line in enumerate(lines)
    if "EXCEPTION CAUGHT" in line or "What went wrong" in line or line.startswith("Error:")
]
for n, head in enumerate(heads[:3]):
    emit(f"{title} cause {n + 1}", head[:3500])
text = full[-18000:]
chunks = []
while text:
    chunks.append(text[-3000:])
    text = text[:-3000]
for i, chunk in enumerate(reversed(chunks)):
    body = chunk.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
    print(f"::error title={title} {i + 1}/{len(chunks)}::{body}")
PY
fi
exit "$status"
