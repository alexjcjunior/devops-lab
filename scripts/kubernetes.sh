#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
export KUBECONFIG="$HOME/.kube/devops-lab-kind"
cluster=devops-lab
namespace=reports
context=kind-devops-lab
network=devops-lab-ministack-recovery_default
node=devops-lab-control-plane
chart=kubernetes/charts/reports
nginx=nginxinc/nginx-unprivileged@sha256:c97ff0bf7cbae369953c6da1232ec14ad9f971d66360c5698db0856a4cd657a0
kubectl_lab() { kubectl --context "$context" "$@"; }

case "${1:-}" in
  cluster)
    if ! kind get clusters | grep -Fxq "$cluster"; then
      umask 077
      mkdir -p "$(dirname "$KUBECONFIG")"
      kind create cluster --name "$cluster" --config kubernetes/kind.yaml --kubeconfig "$KUBECONFIG" --wait 120s
    fi
    kubectl_lab wait --for=condition=Ready "node/$node" --timeout=120s
    if [[ -z $(docker inspect --format "{{with index .NetworkSettings.Networks \"$network\"}}{{.IPAddress}}{{end}}" "$node") ]]; then
      docker network connect --gw-priority -1 "$network" "$node"
    fi
    ;;
  images)
    docker build --platform linux/amd64 --provenance=false --sbom=false --target api -t reports-api:1.0.0-kind.1 app
    docker build --platform linux/amd64 --provenance=false --sbom=false --target worker -t reports-worker:1.0.0-kind.1 app
    if ! docker image inspect "$nginx" >/dev/null 2>&1; then docker pull "$nginx"; fi
    printf 'FROM %s\n' "$nginx" | docker build --platform linux/amd64 --provenance=false --sbom=false -t reports-nginx:1.28.0-kind.1 -
    kind load docker-image --name "$cluster" reports-api:1.0.0-kind.1 reports-worker:1.0.0-kind.1 reports-nginx:1.28.0-kind.1
    ;;
  validate|deploy)
    test "$(docker port ministack 4566/tcp)" = 127.0.0.1:4566
    address=$(docker inspect --format "{{with index .NetworkSettings.Networks \"$network\"}}{{.IPAddress}}{{end}}" ministack)
    python3 -c 'import ipaddress,sys; a=ipaddress.IPv4Address(sys.argv[1]); assert any(a in ipaddress.ip_network(n) for n in ("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16"))' "$address"
    args=(--namespace "$namespace" --set-string "aws.address=$address")
    helm lint "$chart" "${args[@]}"
    kubectl_lab apply --server-side -f kubernetes/manifests/namespace.yaml
    helm template reports "$chart" "${args[@]}" |
      kubectl_lab -n "$namespace" apply --dry-run=server --validate=strict -f -
    if [[ $1 == deploy ]]; then
      kubectl_lab -n "$namespace" create secret generic reports-local-aws \
        --from-literal=AWS_ACCESS_KEY_ID=test --from-literal=AWS_SECRET_ACCESS_KEY=test \
        --dry-run=client -o yaml | kubectl_lab -n "$namespace" apply --server-side -f -
      helm upgrade --install reports "$chart" "${args[@]}" --kube-context "$context" --wait --timeout 180s
      for app in api worker nginx; do
        kubectl_lab -n "$namespace" rollout status "deployment/reports-$app" --timeout=120s
      done
    fi
    ;;
  diagnose)
    kubectl_lab -n "$namespace" get deployment,pod,svc,endpointslice -o wide
    kubectl_lab -n "$namespace" get events --sort-by=.metadata.creationTimestamp
    ;;
  *) echo "usage: $0 {cluster|images|validate|deploy|diagnose}" >&2; exit 2;;
esac
