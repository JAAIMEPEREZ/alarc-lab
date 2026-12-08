#!/usr/bin/env bash
# The lab runs on demand: alarc also runs production services in 11 GiB of RAM,
# so k3s and Jenkins are only up for a working or demo session.
# Usage: sudo scripts/lab.sh start|stop|status|jenkins
set -euo pipefail
export KUBECONFIG=${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}

memory() {
  ps -eo rss,comm | awk '/k3s|containerd|java/ {s += $1} END {printf "Memory used by k3s, containerd and Jenkins: %.0f MB\n", s / 1024}'
}

case "${1:-}" in
  start)
    systemctl start k3s
    kubectl wait --for=condition=Ready node --all --timeout=180s
    if kubectl get namespace jenkins >/dev/null 2>&1; then
      kubectl -n jenkins rollout status statefulset/jenkins --timeout=600s
    fi
    kubectl get pods -A
    memory
    ;;
  stop)
    # Stopping the service leaves the containers running (by design, for upgrades);
    # k3s-killall.sh stops them too and removes only the KUBE-, CNI- and flannel
    # iptables chains. The cluster data is kept.
    systemctl stop k3s
    /usr/local/bin/k3s-killall.sh
    memory
    ;;
  status)
    echo "k3s: $(systemctl is-active k3s || true) (enabled at boot: $(systemctl is-enabled k3s || true))"
    if systemctl is-active --quiet k3s; then
      kubectl get nodes
      kubectl get pods -A
    fi
    memory
    ;;
  jenkins)
    echo "Jenkins on http://127.0.0.1:8080 (Ctrl+C to stop). From another machine, tunnel first:"
    echo "  ssh -L 8080:127.0.0.1:8080 <user>@<host>"
    echo "Admin password: kubectl -n jenkins get secret jenkins -o jsonpath='{.data.jenkins-admin-password}' | base64 -d"
    exec kubectl -n jenkins port-forward svc/jenkins 8080:8080
    ;;
  *)
    echo "Usage: sudo $0 start|stop|status|jenkins" >&2
    exit 2
    ;;
esac
