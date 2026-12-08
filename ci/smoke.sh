#!/usr/bin/env bash
# Smoke test: the page served by a Service contains the expected text.
# Usage: ci/smoke.sh NAMESPACE SERVICE EXPECTED_TEXT [LOCAL_PORT]
# Retries for about a minute with a fresh port-forward each time, because
# during a rollout a forward can land on a pod that is being replaced.
set -euo pipefail

ns=$1
svc=$2
want=$3
port=${4:-18080}
pf=""
body=""

stop_forward() {
  if [ -n "$pf" ]; then
    kill "$pf" 2>/dev/null || true
    wait "$pf" 2>/dev/null || true
    pf=""
  fi
}
trap stop_forward EXIT

for _ in $(seq 1 30); do
  kubectl -n "$ns" port-forward "svc/$svc" "$port:80" >/dev/null 2>&1 &
  pf=$!
  sleep 1
  if body=$(curl -fsS --max-time 3 "http://127.0.0.1:$port/" 2>/dev/null) && grep -qF -- "$want" <<<"$body"; then
    echo "OK  $ns/$svc serves: $want"
    exit 0
  fi
  stop_forward
  sleep 1
done

echo "FAIL $ns/$svc: expected \"$want\", got:"
echo "${body:-<no response>}"
exit 1
