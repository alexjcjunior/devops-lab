#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"
export KUBECONFIG="$HOME/.kube/devops-lab-kind"
k() { kubectl --context kind-devops-lab "$@"; }
k apply -f monitoring/prometheus.yaml
k -n monitoring create configmap reports-dashboard --from-file=monitoring/reports-dashboard.json --dry-run=client -o yaml | k apply -f -
k apply -f monitoring/grafana.yaml
for deployment in prometheus grafana; do k -n monitoring rollout status "deploy/$deployment" --timeout=180s; done
