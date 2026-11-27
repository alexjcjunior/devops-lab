#!/usr/bin/env bash
set -euo pipefail

# Run from the repository root. All writes go to an isolated emulator.
project="reports-test-$$"
emulator="$project-ministack"
export REPORTS_NETWORK="$project-net"
export REPORTS_API_PORT=18080
endpoint=http://127.0.0.1:14570
compose=(docker compose -p "$project" -f app/compose.yml)
image=ministackorg/ministack@sha256:e4df975ccacaf75363b297cc0aad5770752f99857160b5d4a1a97f8d1554f443
aws_local() {
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent AWS_ACCESS_KEY_ID=test \
    AWS_SECRET_ACCESS_KEY=test AWS_EC2_METADATA_DISABLED=true AWS_MAX_ATTEMPTS=1 \
    NO_PROXY=127.0.0.1 aws --no-cli-pager --cli-connect-timeout 2 --cli-read-timeout 4 \
    --region us-east-1 --endpoint-url "$endpoint" "$@"
}
stop_fixture() {
  "${compose[@]}" stop api worker || true
  if [[ $(docker inspect --format '{{.State.Running}}' "$emulator" 2>/dev/null) == true ]]; then
    docker stop -t 30 "$emulator"
  fi
}
trap stop_fixture EXIT
docker network create "$REPORTS_NETWORK"
docker volume create "$project-state"
docker volume create "$project-s3"
docker run --pull=never -d --name "$emulator" --network "$REPORTS_NETWORK" --network-alias ministack \
  --stop-timeout 30 --memory 512m --cpus 1 -p 127.0.0.1:14570:4566 \
  -e PERSIST_STATE=1 -e STATE_DIR=/var/lib/ministack/state \
  -e S3_PERSIST=1 -e S3_DATA_DIR=/var/lib/ministack/s3 \
  -v "$project-state:/var/lib/ministack/state" -v "$project-s3:/var/lib/ministack/s3" "$image"
for _ in {1..20}; do
  if aws_local s3api list-buckets >/dev/null 2>&1; then break; fi
  sleep 1
done
aws_local s3api create-bucket --bucket devops-lab-relatorios
aws_local s3api put-bucket-versioning --bucket devops-lab-relatorios --versioning-configuration Status=Enabled
aws_local sqs create-queue --queue-name devops-lab-relatorios-fila
aws_local dynamodb create-table --table-name devops-lab-relatorios-indice \
  --attribute-definitions AttributeName=report_id,AttributeType=S \
  --key-schema AttributeName=report_id,KeyType=HASH --billing-mode PAY_PER_REQUEST
"${compose[@]}" build api worker tests
"${compose[@]}" up -d --no-build api worker
test_api() {
  local mounts=() reports=()
  if [[ -n ${REPORTS_JUNIT_DIR:-} ]]; then
    mounts=(--volume "$REPORTS_JUNIT_DIR:/junit")
    reports=(--junitxml="/junit/integration-$1.xml")
  fi
  "${compose[@]}" run --rm --no-deps -e REPORTS_TEST_API=http://api:8080 "${mounts[@]}" tests \
    python -m pytest -q -p no:cacheprovider "${reports[@]}" tests/integration/test_pipeline.py::"$1" ${2:+tests/integration/test_pipeline.py::$2}
}
test_api test_pipeline test_worker_retry_limit
docker stop -t 30 "$emulator"
test_api test_dependency_outage
"${compose[@]}" ps worker
docker start "$emulator"
test_api test_dependency_recovery
"${compose[@]}" logs --no-color --tail 40 api worker
