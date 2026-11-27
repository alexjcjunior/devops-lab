#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"
export KUBECONFIG="$HOME/.kube/devops-lab-kind"
umask 077
k() { kubectl --context kind-devops-lab "$@"; }

case "${1:-}" in
  install)
    k create namespace argocd --dry-run=client -o yaml | k apply -f -
    k apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.4.0/manifests/install.yaml
    k -n argocd rollout status deploy/argocd-repo-server --timeout=240s
    ;;
  sync)
    directory="$HOME/.local/share/devops-lab/gitops"
    repo="$directory/reports.git"
    mkdir -p "$directory"
    if [[ ! -d $repo ]]; then git init --bare --initial-branch=main "$repo"; fi
    g() { git --git-dir="$repo" --work-tree="$PWD" "$@"; }
    g read-tree --empty
    g add -- kubernetes/charts/reports
    if ! g diff --cached --quiet; then
      g -c user.name='DevOps Lab' -c user.email='gitops@localhost' commit -m 'Sync reports Helm chart'
    fi
    g update-server-info
    revision=$(g rev-parse HEAD)
    tar --exclude=index --exclude=hooks -czf "$directory/reports.tar.gz" -C "$repo" .
    k -n argocd create configmap reports-git-snapshot --from-file="$directory/reports.tar.gz" \
      --dry-run=client -o yaml | k apply -f -
    k apply -f argocd/git-source.yaml
    k -n argocd set env deploy/git-source "GIT_REVISION=$revision"
    k -n argocd rollout status deploy/git-source --timeout=120s
    address=$(docker inspect --format '{{(index .NetworkSettings.Networks "devops-lab-ministack-recovery_default").IPAddress}}' ministack)
    python3 -c 'import ipaddress,sys; assert ipaddress.IPv4Address(sys.argv[1]).is_private' "$address"
    sed "s/MINISTACK_PRIVATE_IP/$address/" argocd/application.yaml | k apply -f -
    k -n argocd annotate app reports argocd.argoproj.io/refresh=hard --overwrite
    echo "Git revision: $revision"
    k -n argocd wait app/reports --for=jsonpath='{.status.sync.revision}'="$revision" --timeout=180s
    k -n argocd wait app/reports --for=jsonpath='{.status.sync.status}'=Synced --timeout=120s
    k -n argocd wait app/reports --for=jsonpath='{.status.health.status}'=Healthy --timeout=120s
    ;;
  argocd-ui) exec kubectl --context kind-devops-lab -n argocd port-forward --address 127.0.0.1 svc/argocd-server 18443:443 ;;
  prometheus-ui) exec kubectl --context kind-devops-lab -n monitoring port-forward --address 127.0.0.1 svc/prometheus 19090:9090 ;;
  grafana-ui) exec kubectl --context kind-devops-lab -n monitoring port-forward --address 127.0.0.1 svc/grafana 13000:3000 ;;
  *) echo "usage: $0 {install|sync|argocd-ui|prometheus-ui|grafana-ui}" >&2; exit 2;;
esac
