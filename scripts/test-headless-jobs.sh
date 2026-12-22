#!/bin/bash
# Test script: launches a few headless batch jobs to exercise the monitoring widget.
# Usage: ./scripts/test-headless-jobs.sh
#
# The token is read from $CANFAR_TOKEN, else from Verbinal's Keychain entry
# (service: com.codebg.Verbinal, account: AuthToken), else asked for. It is never
# an argument: arguments stay in the shell history and in process listings.
#
# To log in for one:
#   read -rs PASS; printf %s "$PASS" | curl -sS --data-urlencode username=YOU \
#       --data-urlencode password@- https://ws-cadc.canfar.net/ac/login

set -euo pipefail

SKAHA="https://ws-uv.canfar.net/skaha/v1"
IMAGE="images.canfar.net/skaha/terminal:1.1.2"

if [ $# -gt 0 ]; then
    echo "Do not pass the token as an argument: set CANFAR_TOKEN instead." >&2
    exit 1
fi
TOKEN="${CANFAR_TOKEN:-}"

# Try reading token from Keychain if not provided
if [ -z "$TOKEN" ]; then
    TOKEN=$(security find-generic-password -s "com.codebg.Verbinal" -a "AuthToken" -w 2>/dev/null || true)
fi

if [ -z "$TOKEN" ] && [ -t 0 ]; then
    read -rsp "CADC token: " TOKEN
    echo ""
fi

if [ -z "$TOKEN" ]; then
    echo "No token in CANFAR_TOKEN or the Keychain (see the top of $0)." >&2
    exit 1
fi

# curl with the token handed over on a file descriptor (printf is a shell builtin).
skaha() {
    curl -sS -K <(printf 'header = "Authorization: Bearer %s"\n' "$TOKEN") "$@"
}

echo "=== Launching test headless jobs ==="
echo "Image: $IMAGE"
echo ""

IDS=()
FAILED=0

# Prints progress to stderr and only the new job's ID to stdout.
launch_job() {
    local name="$1" cmd="$2" label="$3"
    echo "$label" >&2
    local reply status body id
    reply=$(skaha -X POST "$SKAHA/session" -w '\n%{http_code}' \
        --data-urlencode "name=$name" --data-urlencode "image=$IMAGE" \
        --data-urlencode "type=headless" --data-urlencode "cmd=$cmd" \
        --data-urlencode "resourceType=shared") || return 1
    status="${reply##*$'\n'}"
    body="${reply%$'\n'*}"
    id=$(printf '%s' "$body" | tr -d '[]"[:space:]')
    if [[ "$status" != 2?? || ! "$id" =~ ^[a-z0-9]+$ ]]; then
        echo "   -> ERROR (HTTP $status): $body" >&2
        return 1
    fi
    echo "   -> ID: $id" >&2
    echo "$id"
}

start() {
    local id
    if id=$(launch_job "$@"); then IDS+=("$id"); else FAILED=$((FAILED + 1)); fi
}

# Job 1: Quick success — runs 'env' and exits immediately
start "quick-success" "env" "1) Launching 'quick-success' (runs env, finishes fast)..."

# Job 2: Slow runner — sleeps 90s so you can watch it in Running state
start "slow-runner" "sleep 90" "2) Launching 'slow-runner' (sleeps 90s, stays Running)..."

# Job 3: Will fail — runs a command that doesn't exist
start "will-fail" "this-command-does-not-exist" "3) Launching 'will-fail' (bad command, should fail)..."

echo ""
if [ "$FAILED" -gt 0 ]; then
    echo "=== $FAILED job(s) could not be launched ==="
else
    echo "=== Jobs launched ==="
    echo ""
    echo "Expected behavior in Verbinal:"
    echo "  - All 3 appear as Pending, then transition"
    echo "  - 'quick-success' -> Completed (within ~1-2 min) -> notification"
    echo "  - 'slow-runner'   -> Running for ~90s -> Completed -> notification"
    echo "  - 'will-fail'     -> Failed (within ~1 min) -> failure notification"
    echo "  - Dock badge shows active count, decreasing as jobs finish"
fi
echo ""

# Show only headless sessions
echo "=== Headless sessions ==="
SESSIONS=$(skaha -f "$SKAHA/session")
printf '%s' "$SESSIONS" | python3 -I -c '
import json, sys
text = sys.stdin.read()
try:
    headless = [s for s in json.loads(text) if s.get("type") == "headless"]
except (ValueError, AttributeError, TypeError):
    sys.exit("Not a session list: " + text[:500])
if not headless:
    print("  (none)")
for s in headless:
    image = str(s.get("image", "")).split("/")[-1]
    print("  %-12s  %-20s  %-12s  %s" % (s.get("id"), s.get("name"), s.get("status"), image))
'

if [ ${#IDS[@]} -gt 0 ]; then
    echo ""
    echo "--- Cleanup later with: ---"
    for id in "${IDS[@]}"; do
        echo "  curl -sS -X DELETE -H @header-file $SKAHA/session/$id"
    done
    echo "(header-file holds 'Authorization: Bearer <token>'; keep it chmod 600.)"
fi

[ "$FAILED" -eq 0 ]
