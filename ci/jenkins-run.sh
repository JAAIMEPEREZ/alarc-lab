#!/usr/bin/env bash
# Triggers the alarc-lab job in the Jenkins that CI installed, waits for it and
# fails unless the build is SUCCESS. Saves the console log in OUT_DIR.
# Usage: ci/jenkins-run.sh OUT_DIR
set -euo pipefail

out=${1:?OUT_DIR}
mkdir -p "$out"
ns=jenkins
url=http://127.0.0.1:8080
job=alarc-lab

user=$(kubectl -n "$ns" get secret jenkins -o jsonpath='{.data.jenkins-admin-user}' | base64 -d)
pass=$(kubectl -n "$ns" get secret jenkins -o jsonpath='{.data.jenkins-admin-password}' | base64 -d)
echo "::add-mask::$pass"

kubectl -n "$ns" port-forward svc/jenkins 8080:8080 >/dev/null 2>&1 &
pf=$!
jar=$(mktemp)
trap 'kill "$pf" 2>/dev/null || true; rm -f "$jar"' EXIT

api() { curl -fsS -u "$user:$pass" "$@"; }

echo "Waiting for the job created by JCasC..."
for _ in $(seq 1 60); do
  api -o /dev/null "$url/job/$job/api/json" 2>/dev/null && break
  sleep 5
done
api -o /dev/null "$url/job/$job/api/json"

crumb=$(api -c "$jar" "$url/crumbIssuer/api/json" | python3 -c 'import json, sys; d = json.load(sys.stdin); print(d["crumbRequestField"] + ":" + d["crumb"])')
api -b "$jar" -H "$crumb" -X POST "$url/job/$job/build" -o /dev/null
echo "Build requested."

result=""
for _ in $(seq 1 150); do
  result=$(api "$url/job/$job/1/api/json" 2>/dev/null \
    | python3 -c 'import json, sys; d = json.load(sys.stdin); print("" if d.get("building") else (d.get("result") or ""))' 2>/dev/null || true)
  [ -n "$result" ] && break
  sleep 4
done

api "$url/job/$job/1/consoleText" > "$out/jenkins-console.txt" || true
cat "$out/jenkins-console.txt"
echo "Build #1: ${result:-did not finish in time}"
{
  echo "### Jenkins build #1: ${result:-did not finish in time}"
  echo '```'
  tail -n 40 "$out/jenkins-console.txt"
  echo '```'
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
test "$result" = SUCCESS
