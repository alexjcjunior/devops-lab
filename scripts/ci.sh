#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"
umask 077
out="$PWD/ci-out"
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$out"
export CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1 AWS_EC2_METADATA_DISABLED=true
export TF_PLUGIN_CACHE_DIR="$PWD/.ci-cache/terraform"
export TRIVY_CACHE_DIR="$PWD/.ci-cache/trivy"
kind_chart=kubernetes/charts/reports
version=0.76.0

terraform_local() {
  env -i PATH="$PATH" HOME=/nonexistent CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1 \
    TF_PLUGIN_CACHE_DIR="$TF_PLUGIN_CACHE_DIR" AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
    AWS_EC2_METADATA_DISABLED=true AWS_ENDPOINT_URL=http://127.0.0.1:4566 \
    NO_PROXY=127.0.0.1 terraform "$@"
}

trivy_local() {
  trivy --config /dev/null --cache-dir "$TRIVY_CACHE_DIR" "$@" --ignorefile /dev/null
}

source_tree() {
  mkdir -p "$scratch/source"
  python3 scripts/ci-source.py "$scratch/source"
}

check_trivy() {
  trivy --version | grep -Fx "Version: $version"
}

unit() {
  install -d -m 0777 "$out/junit"
  docker build --target tests -t reports-ci-tests:1.0.0 app
  docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs /tmp:rw,noexec,nosuid,nodev,size=32m,mode=1777 \
    --mount "type=bind,src=$out/junit,dst=/junit" reports-ci-tests:1.0.0 \
    python -m pytest -q -p no:cacheprovider tests/unit --junitxml=/junit/unit.xml
}

build() {
  local component=$1 tag
  [[ $component == api || $component == worker ]]
  tag=${CI_COMMIT_SHA:-}
  if [[ -z $tag ]]; then
    tag=$(find app -type f \( -path 'app/reports/*' -name '*.py' -o -name Dockerfile -o -name 'requirements*.txt' -o -name .dockerignore \) -print0 |
      sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)
    tag="local-$tag"
  else
    [[ $tag =~ ^[0-9a-f]{40}$ ]]
  fi
  mkdir -p "$out/images"
  docker build --platform linux/amd64 --provenance=false --sbom=false --target "$component" \
    --label "org.opencontainers.image.revision=$tag" -t "reports-$component:$tag" app
  docker image save "reports-$component:$tag" | gzip -c >"$out/images/$component.tar.gz"
  (cd "$out/images"; sha256sum "$component.tar.gz" >"$component.sha256")
}

verify_archive() {
  (cd "$out/images"; sha256sum -c "$1.sha256")
  gzip -dc "$out/images/$1.tar.gz" >"$scratch/$1.tar"
}

security() {
  check_trivy
  source_tree
  mkdir -p "$out/security"
  trivy_local fs --scanners vuln --format json --output "$out/security/dependencies.json" "$scratch/source/app"
  trivy_local config --format json --output "$scratch/iac.json" "$scratch/source"
  python3 - "$scratch/iac.json" "$out/security/iac.json" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text())
for result in data.get("Results") or []:
    for finding in result.get("Misconfigurations") or []:
        (finding.get("CauseMetadata") or {}).pop("Code", None)
Path(sys.argv[2]).write_text(json.dumps(data) + "\n")
PY
  local component blocked=0
  for component in api worker; do
    verify_archive "$component"
    (cd "$scratch"; trivy_local image --input "$component.tar" --scanners vuln \
      --format json --output "$scratch/$component.json")
    python3 - "$scratch/$component.json" "$out/security/$component.json" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text())
(data.get("Metadata") or {}).pop("ImageConfig", None)
Path(sys.argv[2]).write_text(json.dumps(data) + "\n")
PY
    (cd "$scratch"; trivy_local image --input "$component.tar" --scanners secret --image-config-scanners secret \
      --secret-config "" --format json --output "$scratch/$component-secrets.json")
    python3 scripts/ci-security.py secrets "$scratch/$component-secrets.json" \
      "$out/security/$component-secrets.json" || blocked=1
    trivy_local image --input "$scratch/$component.tar" --format cyclonedx \
      --output "$out/security/$component.cdx.json"
  done
  python3 scripts/ci-security.py enforce "$out/security" || blocked=1
  return "$blocked"
}

publish() {
  [[ ${GITLAB_CI:-} == true && ${CI_PIPELINE_SOURCE:-} == push && ${CI_COMMIT_REF_PROTECTED:-} == true ]]
  [[ ${CI_COMMIT_BRANCH:?} == "${CI_DEFAULT_BRANCH:?}" && ${ENABLE_REGISTRY_PUBLISH:-} == true ]]
  [[ ${CI_COMMIT_SHA:?} =~ ^[0-9a-f]{40}$ ]]
  [[ ${CI_REGISTRY_IMAGE:?} == "${CI_REGISTRY:?}/"* ]]
  local auth="$scratch/auth.json" component ref digest
  mkdir -p "$out/publish"
  printf '%s' "${REGISTRY_PUSH_TOKEN:?}" |
    skopeo login --authfile "$auth" --username "${REGISTRY_PUSH_USER:?}" --password-stdin "$CI_REGISTRY"
  for component in api worker; do
    verify_archive "$component"
    ref="$CI_REGISTRY_IMAGE/$component"
    skopeo copy --dest-authfile "$auth" --digestfile "$scratch/digest" \
      "docker-archive:$scratch/$component.tar:reports-$component:$CI_COMMIT_SHA" "docker://$ref:$CI_COMMIT_SHA"
    digest=$(cat "$scratch/digest")
    [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]]
    test "$(skopeo inspect --authfile "$auth" --format '{{.Digest}}' "docker://$ref@$digest")" = "$digest"
    printf '%s@%s\n' "$ref" "$digest" >>"$scratch/images-by-digest.txt"
  done
  install -m 0644 "$scratch/images-by-digest.txt" "$out/publish/images-by-digest.txt"
}

case "${1:-}" in
  validate)
    mkdir -p "$TF_PLUGIN_CACHE_DIR"
    terraform_local fmt -check -recursive terraform
    for root in terraform terraform/services; do
      terraform_local -chdir="$root" init -backend=false -input=false -lockfile=readonly
      terraform_local -chdir="$root" validate -no-color
    done
    helm lint "$kind_chart" --set-string aws.address=172.19.0.2
    helm template reports "$kind_chart" --namespace reports --set-string aws.address=172.19.0.2 >"$scratch/helm.yaml"
    ;;
  secrets)
    check_trivy
    source_tree
    mkdir -p "$out/security"
    trivy_local fs --scanners secret --secret-config "" --format json \
      --output "$scratch/secrets.json" "$scratch/source"
    python3 scripts/ci-security.py secrets "$scratch/secrets.json" "$out/security/secrets.json"
    ;;
  unit) unit ;;
  integration)
    install -d -m 0777 "$out/junit"
    export REPORTS_JUNIT_DIR="$out/junit"
    image=ministackorg/ministack@sha256:e4df975ccacaf75363b297cc0aad5770752f99857160b5d4a1a97f8d1554f443
    if ! docker image inspect "$image" >/dev/null 2>&1; then docker pull "$image"; fi
    bash scripts/test-reports-integration.sh
    ;;
  build) build "${2:?api or worker}" ;;
  security) security ;;
  publish) publish ;;
  *) echo "usage: $0 {validate|secrets|unit|integration|build|security|publish}" >&2; exit 2 ;;
esac
