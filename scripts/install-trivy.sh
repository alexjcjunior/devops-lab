#!/usr/bin/env bash
set -euo pipefail
work=$(mktemp -d)
cd "$work"
root=https://github.com/aquasecurity/trivy/releases/download/v0.76.0
name=trivy_0.76.0_Linux-64bit.tar.gz
curl -fsSL --retry 2 "$root/$name" -o "$name"
curl -fsSL --retry 2 "$root/trivy_0.76.0_checksums.txt" -o checksums
grep -F "  $name" checksums | sha256sum -c
tar -xzf "$name" trivy
install -D -m 755 trivy "$HOME/.local/bin/trivy"
"$HOME/.local/bin/trivy" --version
