#!/usr/bin/env bash
# Screenshots of the Jenkins build and of the page it deployed, for the README.
# Usage: ci/screenshots.sh PYTHON_WITH_PLAYWRIGHT OUT_DIR
set -euo pipefail

py=${1:?PYTHON}
out=${2:?OUT_DIR}
mkdir -p "$out"

user=$(kubectl -n jenkins get secret jenkins -o jsonpath='{.data.jenkins-admin-user}' | base64 -d)
pass=$(kubectl -n jenkins get secret jenkins -o jsonpath='{.data.jenkins-admin-password}' | base64 -d)
echo "::add-mask::$pass"

kubectl -n jenkins port-forward svc/jenkins 8080:8080 >/dev/null 2>&1 &
pf1=$!
kubectl -n lab-helm port-forward svc/estado 8081:80 >/dev/null 2>&1 &
pf2=$!
trap 'kill "$pf1" "$pf2" 2>/dev/null || true' EXIT
sleep 3

JENKINS_USER=$user JENKINS_PASS=$pass "$py" "$(dirname "$0")/screenshots.py" "$out"
ls -l "$out"
