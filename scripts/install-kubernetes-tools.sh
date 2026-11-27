#!/usr/bin/env bash
set -euo pipefail
test "$(uname -m)" = x86_64
tmp=$(mktemp -d)
cd "$tmp"
fetch(){ curl -fsSL --retry 2 "$1" -o "$2"; }
verify(){ printf '%s  %s\n' "$(awk 'NR==1 {print $1}' "$2")" "$1" | sha256sum -c; }
fetch https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl kubectl
fetch https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl.sha256 kubectl.sha256
verify kubectl kubectl.sha256
base=https://github.com/kubernetes-sigs/kind/releases/download/v0.30.0
fetch "$base/kind-linux-amd64" kind-linux-amd64
fetch "$base/kind-linux-amd64.sha256sum" kind.sha256
verify kind-linux-amd64 kind.sha256
fetch https://get.helm.sh/helm-v3.19.0-linux-amd64.tar.gz helm.tar.gz
fetch https://get.helm.sh/helm-v3.19.0-linux-amd64.tar.gz.sha256sum helm.sha256
verify helm.tar.gz helm.sha256
tar -xzf helm.tar.gz
install -d "$HOME/.local/bin"
install -m 0755 kubectl "$HOME/.local/bin/kubectl"
install -m 0755 kind-linux-amd64 "$HOME/.local/bin/kind"
install -m 0755 linux-amd64/helm "$HOME/.local/bin/helm"
"$HOME/.local/bin/kubectl" version --client
"$HOME/.local/bin/kind" version
"$HOME/.local/bin/helm" version --short
